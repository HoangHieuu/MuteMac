import AppKit
import Combine
import MicMuteCore

@MainActor
final class AppModel: ObservableObject {
  @Published private(set) var status = MicrophoneStatus(
    state: .unknown,
    device: nil,
    controlMode: .allInputDevices,
    mechanism: .unavailable,
    detail: "Reading the current microphone state…"
  )
  @Published private(set) var devices: [AudioDeviceDescriptor] = []
  @Published private(set) var isBusy = false
  @Published private(set) var shortcutFailure: ShortcutMonitorFailure?
  @Published private(set) var toggleShortcutFailure: RegisteredShortcutFailure?
  @Published private(set) var isToggleShortcutRegistered = false
  @Published private(set) var holdIsActive = false
  /// Inputs left muted outside the selected control scope. They stay muted
  /// until the user asks for them back, but they are never left unmentioned:
  /// an unreachable muted microphone is silent for every application while the
  /// menu reports the in-scope device as active.
  @Published private(set) var outOfScopeMutedNames: [String] = []

  let settings: SettingsStore
  let permission: PermissionManager
  let launchAtLogin: LaunchAtLoginManager

  private let hardware: CoreAudioHardware
  private let controller: MicrophoneController
  private let shortcutMonitor: GlobalShortcutMonitor
  private let toggleShortcutMonitor: RegisteredToggleShortcutMonitor
  private let feedback = FeedbackPresenter()
  private let diagnostics = DiagnosticLogger.shared
  private var holdMachine = HoldStateMachine()
  private var cancellables: Set<AnyCancellable> = []
  private var notificationTokens: [NSObjectProtocol] = []
  private var refreshTask: Task<Void, Never>?
  private var operationTask: Task<Void, Never>?
  private var startupTask: Task<Void, Never>?
  private var observerRetryTask: Task<Void, Never>?
  private var permissionRefreshTask: Task<Void, Never>?
  private var onboardingWindowController: OnboardingWindowController?
  private var settingsWindowController: SettingsWindowController?
  private var started = false
  private var startupReady = false
  private var pendingAudioTopologyChange = false
  private var userActionGeneration = 0
  private var refreshGeneration = 0

  init(settings: SettingsStore = SettingsStore()) {
    self.settings = settings
    hardware = CoreAudioHardware()
    controller = MicrophoneController(
      hardware: hardware,
      snapshots: FileVolumeSnapshotStore(),
      controlMode: settings.preferences.controlMode
    )
    shortcutMonitor = GlobalShortcutMonitor(
      toggleShortcut: settings.preferences.toggleShortcut,
      holdShortcut: settings.preferences.holdShortcut
    )
    toggleShortcutMonitor = RegisteredToggleShortcutMonitor(
      shortcut: settings.preferences.toggleShortcut
    )
    permission = PermissionManager(monitor: shortcutMonitor)
    launchAtLogin = LaunchAtLoginManager()

    settings.$preferences
      .dropFirst()
      .removeDuplicates()
      .sink { [weak self] preferences in
        self?.preferencesChanged(preferences)
      }
      .store(in: &cancellables)
  }

  var menuDisplayState: MicrophoneState {
    status.state
  }

  var actionTitle: String {
    if settings.preferences.controlMode == .allInputDevices {
      if status.state.isVerifiedMuted { return "Unmute All Microphones" }
      return status.pendingRestoration ? "Restore All Microphones" : "Mute All Microphones"
    }
    if status.pendingRestoration { return "Retry Unmute Microphone" }
    return status.state.isVerifiedMuted ? "Unmute Microphone" : "Mute Microphone"
  }

  var requiresDeferredTermination: Bool {
    holdIsActive || isBusy || refreshTask != nil || operationTask != nil
  }

  var controlledDeviceName: String {
    status.device?.name
      ?? {
        if settings.preferences.controlMode == .allInputDevices {
          return "All system microphones"
        }
        if case .pinned(let uid) = settings.preferences.controlMode {
          return devices.first(where: { $0.uid == uid })?.name ?? "Pinned microphone disconnected"
        }
        return "No input device"
      }()
  }

  /// A verified native mute remains enforceable while active, but a failed
  /// restore is also represented as `pendingRestoration`. Only the former
  /// should trigger automatic re-enforcement. An operation failure means the
  /// user's unmute/recovery intent must be allowed to proceed without an
  /// observer immediately starting a new mute transaction.
  static func shouldReinforceAggregateMute(for status: MicrophoneStatus) -> Bool {
    status.state.isVerifiedMuted
  }

  func start() {
    guard !started else { return }
    started = true
    launchAtLogin.refresh()
    if settings.preferences.launchAtLogin != launchAtLogin.isEnabled {
      settings.preferences.launchAtLogin = launchAtLogin.isEnabled
    }
    installLifecycleObservers()
    permission.refresh()
    startPermissionObservation()
    startupTask = Task { [weak self] in
      guard let self else { return }
      await self.refresh(preserveLogicalMuteOnDeviceChange: false)
      guard !Task.isCancelled, self.started else { return }
      self.startHardwareObservers()
      await self.refresh(preserveLogicalMuteOnDeviceChange: false)
      guard !Task.isCancelled, self.started else { return }
      self.startupReady = true
      self.startToggleShortcutMonitor()
      self.startShortcutMonitorIfAuthorized()
      if !self.settings.preferences.hasCompletedOnboarding {
        self.presentOnboarding()
      }
      self.startupTask = nil
    }
  }

  func stop() {
    userActionGeneration &+= 1
    permissionRefreshTask?.cancel()
    permissionRefreshTask = nil
    startupTask?.cancel()
    startupTask = nil
    cancelScheduledHardwareRefresh()
    observerRetryTask?.cancel()
    observerRetryTask = nil
    recoverHold(reason: "application-termination")
    toggleShortcutMonitor.stop()
    isToggleShortcutRegistered = false
    shortcutMonitor.stop()
    hardware.stopObserving()
    for token in notificationTokens {
      NotificationCenter.default.removeObserver(token)
      DistributedNotificationCenter.default().removeObserver(token)
    }
    notificationTokens.removeAll()
  }

  func prepareForTermination() async {
    userActionGeneration &+= 1
    let pendingRefresh = refreshTask
    startupTask?.cancel()
    startupTask = nil
    cancelScheduledHardwareRefresh()
    await pendingRefresh?.value
    refreshTask = nil
    observerRetryTask?.cancel()
    observerRetryTask = nil
    await operationTask?.value
    if holdIsActive {
      holdIsActive = false
      if case .restoreUnmuted(let uid) = holdMachine.end() {
        let result = await controller.setMuted(false, reason: .hold, deviceUID: uid)
        await diagnostics.record(
          "hold-restored-before-termination",
          level: result.state == .operationFailed ? .error : .info,
          category: "lifecycle",
          deviceUID: uid
        )
      }
    }
    await operationTask?.value
    operationTask = nil
    isBusy = false
    toggleShortcutMonitor.stop()
    isToggleShortcutRegistered = false
    shortcutMonitor.stop()
    hardware.stopObserving()
  }

  func refresh(preserveLogicalMuteOnDeviceChange: Bool = true) async {
    _ = await refreshIfCurrent(
      preserveLogicalMuteOnDeviceChange: preserveLogicalMuteOnDeviceChange,
      expectedGeneration: nil
    )
  }

  @discardableResult
  private func refreshIfCurrent(
    preserveLogicalMuteOnDeviceChange: Bool,
    expectedGeneration: Int?
  ) async -> Bool {
    let refreshed = await controller.refresh(
      preserveLogicalMuteOnDeviceChange: preserveLogicalMuteOnDeviceChange
    )
    var availableDevices: [AudioDeviceDescriptor]?
    do {
      availableDevices = try await controller.availableDevices()
    } catch {
      await diagnostics.record(
        "device-enumeration-failed",
        level: .error,
        category: "audio",
        fields: ["error": error.localizedDescription]
      )
    }
    let stranded = await controller.outOfScopeMutedDevices()
    guard expectedGeneration == nil || expectedGeneration == userActionGeneration else {
      return false
    }
    status = refreshed
    if let availableDevices { devices = availableDevices }
    outOfScopeMutedNames = stranded.map(\.name).sorted()
    return true
  }

  /// Explicit user action. Narrowing the control scope never opens a
  /// microphone on its own, so restoring these inputs has to be asked for.
  func clearOutOfScopeMutes() {
    guard !isBusy else { return }
    userActionGeneration &+= 1
    cancelScheduledHardwareRefresh()
    isBusy = true
    operationTask = Task {
      let failures = await controller.clearOutOfScopeMutes()
      await refresh(preserveLogicalMuteOnDeviceChange: false)
      isBusy = false
      if !failures.isEmpty {
        let summary = failures.keys.sorted().map { "\($0): \(failures[$0] ?? "")" }
        status.detail = appendedDetail(
          status.detail,
          "Some inputs outside the current scope stayed muted. " + summary.joined(separator: " ")
        )
      }
      await diagnostics.record(
        failures.isEmpty ? "out-of-scope-mutes-cleared" : "out-of-scope-mutes-partially-cleared",
        level: failures.isEmpty ? .info : .error,
        category: "audio",
        fields: ["failures": String(failures.count)]
      )
      operationTask = nil
    }
  }

  private func appendedDetail(_ existing: String?, _ addition: String) -> String {
    guard let existing, !existing.isEmpty else { return addition }
    return existing + " " + addition
  }

  func toggleMicrophone(source: MicrophoneAction = .manual) {
    guard !isBusy else { return }
    userActionGeneration &+= 1
    cancelScheduledHardwareRefresh()
    isBusy = true
    operationTask = Task {
      let operation = await controller.toggleWithIntent()
      let result = operation.status
      status = result
      isBusy = false
      feedback.present(
        status: result,
        intent: operation.intent,
        preferences: settings.preferences
      )
      await recordOperation(source: source, status: result)
      operationTask = nil
    }
  }

  func beginHold() {
    guard !isBusy, !holdIsActive else { return }
    userActionGeneration &+= 1
    cancelScheduledHardwareRefresh()
    holdIsActive = true
    operationTask = Task {
      let actual = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
      status = actual
      guard holdIsActive else {
        operationTask = nil
        return
      }
      switch holdMachine.begin(status: actual) {
      case .mute:
        isBusy = true
        let result = await controller.setMuted(true, reason: .hold)
        let muteApplied = result.state.isVerifiedMuted || result.pendingRestoration
        if let uid = result.device?.uid,
          HoldStateMachine.resolveMuteCompletion(
            holdIsStillActive: holdIsActive,
            muteSucceeded: muteApplied,
            deviceUID: uid
          ) == .restoreImmediately(deviceUID: uid)
        {
          _ = await controller.setMuted(false, reason: .hold, deviceUID: uid)
          await refresh(preserveLogicalMuteOnDeviceChange: false)
          isBusy = false
          operationTask = nil
          return
        }
        guard holdIsActive else {
          isBusy = false
          operationTask = nil
          return
        }
        holdMachine.markMuteApplied(muteApplied)
        status = result
        isBusy = false
        feedback.present(status: result, intent: .mute, preferences: settings.preferences)
        await recordOperation(source: .holdBegan, status: result)
      case .keepMuted:
        break
      case .ignoreRepeatedKeyDown, .unavailable:
        holdIsActive = false
      }
      operationTask = nil
    }
  }

  func endHold(recoveryReason: String? = nil) {
    guard holdIsActive else { return }
    userActionGeneration &+= 1
    cancelScheduledHardwareRefresh()
    holdIsActive = false
    let decision = holdMachine.end()
    switch decision {
    case .restoreUnmuted(let uid):
      isBusy = true
      operationTask = Task {
        let result = await controller.setMuted(false, reason: .hold, deviceUID: uid)
        await refresh(preserveLogicalMuteOnDeviceChange: false)
        isBusy = false
        feedback.present(status: result, intent: .unmute, preferences: settings.preferences)
        await diagnostics.record(
          recoveryReason == nil ? "hold-ended" : "hold-recovered",
          level: result.state == .operationFailed ? .error : .info,
          category: "shortcut",
          deviceUID: uid,
          fields: recoveryReason.map { ["reason": $0] } ?? [:]
        )
        operationTask = nil
      }
    case .keepMuted, .noActiveSession:
      break
    }
  }

  func testToggleShortcut() {
    toggleMicrophone(source: .toggle)
  }

  func testHoldShortcut() {
    beginHold()
    Task {
      try? await Task.sleep(for: .milliseconds(700))
      endHold(recoveryReason: "settings-test")
    }
  }

  func setControlMode(_ mode: DeviceControlMode) {
    settings.preferences.controlMode = mode
  }

  func setLaunchAtLogin(_ enabled: Bool) {
    launchAtLogin.setEnabled(enabled)
    settings.preferences.launchAtLogin = launchAtLogin.isEnabled
    if case .failed(let message) = launchAtLogin.state {
      status = MicrophoneStatus(
        state: .operationFailed,
        device: status.device,
        controlMode: settings.preferences.controlMode,
        mechanism: status.mechanism,
        detail: "Launch at Login could not be changed: \(message)",
        canToggle: status.canToggle
      )
    }
  }

  func requestShortcutPermission() {
    permission.request()
    startShortcutMonitorIfAuthorized()
  }

  func recheckShortcutPermission() {
    permission.refresh()
    startShortcutMonitorIfAuthorized()
  }

  func presentOnboarding() {
    if let onboardingWindowController {
      onboardingWindowController.showWindow(nil)
      onboardingWindowController.window?.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      return
    }
    let controller = OnboardingWindowController(model: self, settings: settings)
    onboardingWindowController = controller
    controller.onClose = { [weak self] in self?.onboardingWindowController = nil }
    controller.showWindow(nil)
    controller.window?.center()
    controller.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func presentSettings() {
    if let settingsWindowController {
      settingsWindowController.showWindow(nil)
      settingsWindowController.window?.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      return
    }
    let controller = SettingsWindowController(model: self)
    settingsWindowController = controller
    controller.onClose = { [weak self] in self?.settingsWindowController = nil }
    controller.showWindow(nil)
    controller.window?.center()
    controller.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func completeOnboarding() {
    settings.preferences.hasCompletedOnboarding = true
    onboardingWindowController?.close()
    onboardingWindowController = nil
  }

  func exportDiagnostics() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "MicMute-diagnostics-\(Self.dateStamp()).txt"
    panel.allowedContentTypes = [.plainText]
    panel.canCreateDirectories = true
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        ?? "development"
      let system = ProcessInfo.processInfo.operatingSystemVersionString
      let text = await diagnostics.exportText(appVersion: version, systemDescription: system)
      do {
        try text.write(to: url, atomically: true, encoding: .utf8)
      } catch {
        status.detail = "Diagnostics export failed: \(error.localizedDescription)"
      }
    }
  }

  private func preferencesChanged(_ preferences: AppPreferences) {
    userActionGeneration &+= 1
    cancelScheduledHardwareRefresh()
    shortcutMonitor.update(toggle: preferences.toggleShortcut, hold: preferences.holdShortcut)
    toggleShortcutMonitor.update(shortcut: preferences.toggleShortcut)
    Task {
      await controller.setControlMode(preferences.controlMode)
      await refresh()
    }
    startToggleShortcutMonitor()
    if permission.inputMonitoringGranted { startShortcutMonitorIfAuthorized() }
  }

  private func startToggleShortcutMonitor() {
    guard startupReady else { return }
    isToggleShortcutRegistered = false
    do {
      try toggleShortcutMonitor.start { [weak self] in
        Task { @MainActor in self?.toggleMicrophone(source: .toggle) }
      }
      toggleShortcutFailure = nil
      isToggleShortcutRegistered = true
      Task {
        await diagnostics.record(
          "toggle-shortcut-registered",
          category: "shortcut"
        )
      }
    } catch let failure as RegisteredShortcutFailure {
      toggleShortcutFailure = failure
      Task {
        await diagnostics.record(
          "toggle-shortcut-registration-failed",
          level: .error,
          category: "shortcut",
          fields: ["error": failure.localizedDescription]
        )
      }
    } catch {
      toggleShortcutFailure = .registrationFailed(-1)
      Task {
        await diagnostics.record(
          "toggle-shortcut-registration-failed",
          level: .error,
          category: "shortcut",
          fields: ["error": error.localizedDescription]
        )
      }
    }
  }

  private func startShortcutMonitorIfAuthorized() {
    guard startupReady else { return }
    permission.refresh()
    guard permission.inputMonitoringGranted else {
      shortcutFailure = .permissionRequired
      shortcutMonitor.stop()
      return
    }
    do {
      try shortcutMonitor.start { [weak self] event in
        Task { @MainActor in self?.handleShortcut(event) }
      } onFailure: { [weak self] failure in
        Task { @MainActor in
          self?.shortcutFailure = failure
          self?.permission.refresh()
        }
      }
      shortcutFailure = nil
    } catch let failure as ShortcutMonitorFailure {
      shortcutFailure = failure
    } catch {
      shortcutFailure = .eventTapCreationFailed
    }
  }

  private func startPermissionObservation() {
    permissionRefreshTask?.cancel()
    permissionRefreshTask = Task { [weak self] in
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: .seconds(1))
        } catch {
          return
        }
        guard let self else { return }
        let wasGranted = permission.inputMonitoringGranted
        permission.refresh()
        switch ShortcutPermissionTransition(
          previous: wasGranted,
          current: permission.inputMonitoringGranted
        ) {
        case .granted:
          startShortcutMonitorIfAuthorized()
        case .revoked:
          shortcutFailure = .permissionRequired
          shortcutMonitor.stop()
        case .unchanged:
          break
        }
      }
    }
  }

  private func handleShortcut(_ event: RoutedShortcutEvent) {
    switch event {
    case .toggle: toggleMicrophone(source: .toggle)
    case .holdDown: beginHold()
    case .holdUp: endHold()
    }
  }

  private func startHardwareObservers() {
    observerRetryTask?.cancel()
    observerRetryTask = nil
    do {
      try hardware.startObserving { [weak self] event in
        Task { @MainActor in self?.scheduleHardwareRefresh(event) }
      }
      // A successful registration supersedes any previously scheduled retry.
    } catch {
      Task {
        await diagnostics.record(
          "observer-registration-failed",
          level: .error,
          category: "audio",
          fields: ["error": error.localizedDescription]
        )
      }
      // Core Audio enumeration can briefly fail while a device is being
      // attached or coreaudiod is restarting. `startObserving` removes
      // partially installed listeners on failure, so retry registration
      // instead of silently losing hard-mute enforcement.
      guard started else { return }
      let retryGeneration = userActionGeneration
      observerRetryTask = Task { [weak self] in
        do {
          try await Task.sleep(for: .seconds(2))
        } catch {
          return
        }
        guard !Task.isCancelled else { return }
        guard let self,
          self.started,
          self.userActionGeneration == retryGeneration
        else { return }
        self.startHardwareObservers()
      }
    }
  }

  private func scheduleHardwareRefresh(_ event: AudioHardwareEvent) {
    if event == .devicesChanged { pendingAudioTopologyChange = true }
    refreshTask?.cancel()
    refreshGeneration &+= 1
    let scheduledRefreshGeneration = refreshGeneration
    let scheduledGeneration = userActionGeneration
    refreshTask = Task {
      defer {
        if scheduledRefreshGeneration == refreshGeneration {
          refreshTask = nil
        }
      }
      try? await Task.sleep(for: .milliseconds(80))
      guard !Task.isCancelled else { return }
      guard scheduledGeneration == userActionGeneration else { return }
      let topologyChanged = pendingAudioTopologyChange
      pendingAudioTopologyChange = false
      let effectiveEvent: AudioHardwareEvent = topologyChanged ? .devicesChanged : event
      if holdIsActive {
        switch effectiveEvent {
        case .defaultInputChanged, .devicesChanged:
          if settings.preferences.controlMode == .allInputDevices {
            let held = await controller.setMuted(true, reason: .hold)
            guard scheduledGeneration == userActionGeneration else { return }
            holdMachine.markMuteApplied(held.state.isVerifiedMuted || held.pendingRestoration)
            status = held
          } else {
            await transitionActiveHoldToCurrentDevice()
          }
        case .deviceStateChanged(let uid):
          if settings.preferences.controlMode == .allInputDevices {
            let held = await controller.setMuted(true, reason: .hold)
            guard scheduledGeneration == userActionGeneration else { return }
            holdMachine.markMuteApplied(held.state.isVerifiedMuted || held.pendingRestoration)
            status = held
          } else if let session = holdMachine.session, session.deviceUID == uid {
            let held = await controller.setMuted(true, reason: .hold, deviceUID: uid)
            guard scheduledGeneration == userActionGeneration else { return }
            holdMachine.markMuteApplied(held.state.isVerifiedMuted)
            status = held
          }
        }
      } else if settings.preferences.controlMode == .allInputDevices,
        Self.shouldReinforceAggregateMute(for: status)
      {
        // A driver or recording client may clear the device mute flag.
        // Keep the user-requested aggregate mute enforced until MicMute itself
        // performs the unmute transaction.
        guard scheduledGeneration == userActionGeneration else { return }
        let enforced = await controller.setMuted(true, reason: .toggle)
        guard scheduledGeneration == userActionGeneration else { return }
        status = enforced
        do {
          devices = try await controller.availableDevices()
        } catch {
          await diagnostics.record(
            "device-enumeration-failed",
            level: .error,
            category: "audio",
            fields: ["error": error.localizedDescription]
          )
        }
      } else if status.state.isVerifiedMuted,
        case .deviceStateChanged(let uid) = effectiveEvent,
        status.device?.uid == uid
      {
        // Re-apply a verified single-device native mute when another client or
        // driver changes the selected input, without treating the external
        // change as an unmute or discarding legacy recovery metadata.
        guard scheduledGeneration == userActionGeneration else { return }
        let enforced = await controller.setMuted(true, reason: .toggle, deviceUID: uid)
        guard scheduledGeneration == userActionGeneration else { return }
        status = enforced
      } else {
        let shouldReinforceAfterRefresh = status.state.isVerifiedMuted
        let applied = await refreshIfCurrent(
          preserveLogicalMuteOnDeviceChange: true,
          expectedGeneration: scheduledGeneration
        )
        guard applied, scheduledGeneration == userActionGeneration else { return }
        if shouldReinforceAfterRefresh,
          !status.state.isVerifiedMuted,
          !status.pendingRestoration,
          let uid = status.device?.uid
        {
          // Device notifications can coalesce with an external mute change and
          // no longer carry the affected UID. Refresh first so default-device
          // transitions remain correct, then re-apply only a retained,
          // non-recovery mute transaction.
          guard scheduledGeneration == userActionGeneration else { return }
          let enforced = await controller.setMuted(true, reason: .toggle, deviceUID: uid)
          guard scheduledGeneration == userActionGeneration else { return }
          status = enforced
        }
      }
      if topologyChanged {
        startHardwareObservers()
      }
    }
  }

  private func cancelScheduledHardwareRefresh() {
    refreshTask?.cancel()
    refreshTask = nil
    refreshGeneration &+= 1
  }

  private func transitionActiveHoldToCurrentDevice() async {
    guard holdIsActive else { return }
    if let previous = holdMachine.session {
      _ = holdMachine.end()
      if previous.muteWasApplied {
        _ = await controller.setMuted(false, reason: .hold, deviceUID: previous.deviceUID)
      }
    }
    guard holdIsActive else { return }
    let actual = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    status = actual
    guard holdIsActive else { return }
    switch holdMachine.begin(status: actual) {
    case .mute:
      guard let uid = actual.device?.uid else { return }
      let held = await controller.setMuted(true, reason: .hold, deviceUID: uid)
      if HoldStateMachine.resolveMuteCompletion(
        holdIsStillActive: holdIsActive,
        muteSucceeded: held.state.isVerifiedMuted || held.pendingRestoration,
        deviceUID: uid
      ) == .restoreImmediately(deviceUID: uid) {
        _ = await controller.setMuted(false, reason: .hold, deviceUID: uid)
        await refresh(preserveLogicalMuteOnDeviceChange: false)
        return
      }
      guard holdIsActive else { return }
      holdMachine.markMuteApplied(held.state.isVerifiedMuted || held.pendingRestoration)
      status = held
    case .keepMuted:
      break
    case .ignoreRepeatedKeyDown, .unavailable:
      break
    }
  }

  private func installLifecycleObservers() {
    let center = NSWorkspace.shared.notificationCenter
    notificationTokens.append(
      center.addObserver(
        forName: NSWorkspace.willSleepNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in self?.recoverHold(reason: "system-sleep") }
      })
    notificationTokens.append(
      center.addObserver(
        forName: NSWorkspace.didWakeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in self?.recoverAfterWake() }
      })
    notificationTokens.append(
      NotificationCenter.default.addObserver(
        forName: NSApplication.willTerminateNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in self?.stop() }
      })
    notificationTokens.append(
      NotificationCenter.default.addObserver(
        forName: NSApplication.didBecomeActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in self?.recheckShortcutPermission() }
      })
    notificationTokens.append(
      DistributedNotificationCenter.default().addObserver(
        forName: Notification.Name("com.apple.screenIsLocked"),
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in self?.recoverHold(reason: "screen-lock") }
      })
  }

  private func recoverHold(reason: String) {
    shortcutMonitor.recoverActiveHold()
    if holdIsActive { endHold(recoveryReason: reason) }
  }

  private func recoverAfterWake() {
    permission.refresh()
    startToggleShortcutMonitor()
    startShortcutMonitorIfAuthorized()
    startHardwareObservers()
    Task { await refresh(preserveLogicalMuteOnDeviceChange: false) }
  }

  private func recordOperation(source: MicrophoneAction, status: MicrophoneStatus) async {
    await diagnostics.record(
      status.state == .operationFailed ? "operation-failed" : "operation-verified",
      level: status.state == .operationFailed ? .error : .info,
      category: "audio",
      deviceUID: status.device?.uid,
      fields: [
        "action": source.rawValue,
        "state": status.state.rawValue,
        "mechanism": status.mechanism.rawValue,
        "latencyMs": status.operationLatencyMilliseconds.map { String(format: "%.2f", $0) }
          ?? "unknown",
      ]
    )
  }

  private static func dateStamp() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return formatter.string(from: Date())
  }
}
