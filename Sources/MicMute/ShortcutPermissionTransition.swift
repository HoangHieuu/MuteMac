enum ShortcutPermissionTransition: Equatable {
  case unchanged
  case granted
  case revoked

  init(previous: Bool, current: Bool) {
    switch (previous, current) {
    case (false, true): self = .granted
    case (true, false): self = .revoked
    default: self = .unchanged
    }
  }
}
