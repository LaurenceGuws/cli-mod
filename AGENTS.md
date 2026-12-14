# cli-mod source contract

Read README.md, docs/grammar.md and decisionlog.md before changing the public
interface. Source and tests own current behavior; proposed directions are not
implemented guarantees.

- This is an independent Zig module, not an executable, service, shell framework
  or application runtime. Consumer commands, actions, validation and execution
  remain consumer-owned.
- Keep the library dependency-free beyond Zig's standard library. Do not import
  product source or depend on a particular shell, host layout or terminal UI.
- Prefer direct declarations and control flow. One grammar must serve the parser
  and future help, completion and introspection interfaces. No separate mirrored
  command catalogue.
- The grammar discovery document is a versioned public wire contract, not
  serialization of internal implementation types. Preserve v1 field meanings;
  expose no runtime values, internal action tags or implicit execution.
- Parsing borrows argv and uses explicit bounded caller storage. Do not perform
  I/O, dispatch actions, implicitly allocate or silently reinterpret arguments.
- Preserve exact forwarded arguments, deterministic failure identity and
  machine-readable consumer contracts. Never include arbitrary argument bytes
  in default diagnostics; the consumer decides what is safe to disclose.
- Public declarations require documentation of ownership, lifetime, bounds and
  failure behavior where relevant. Tests must cover rejected inputs as well as
  accepted ones.
- Use the pinned Zig version. Run zig build check in Debug and ReleaseSafe
  before a source acceptance checkpoint. All owned Zig files must pass
  zig-audit; no broad exemptions or silent baseline.
- Package consumers pin an exact revision and content hash. A local library
  change does not authorize consumer migrations or installed release changes.
