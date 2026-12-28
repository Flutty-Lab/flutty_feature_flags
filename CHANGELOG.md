## 0.2.0

- Add platform targeting: `FlagContext.platform` (injected by the app like
  every other input, conventional lowercase system names) and the built-in
  `PlatformRule`, parsed from `{"platforms": ["android", "ios"]}` with the
  same case-insensitive list semantics as `flavors`.

## 0.1.0

- Initial release: client-side feature flag evaluation engine (`FlagContext`,
  built-in rules, JSON rule parser, `FlagSource` abstractions with
  `StaticFlagSource`, `OverrideFlagSource`, `CompositeFlagSource`,
  `FeatureFlagService`, and `UpdatePolicy`).
