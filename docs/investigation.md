# Investigation of installed Codex computer use

Inspected on 2026-11-13 on this Mac. The goal was an independent computer-use MCP that other agents can run, plus evidence about Codex's architecture.

This document records the first investigation and its then-unresolved limitations. The [follow-up benchmark report](benchmark.md) supersedes the historical pointer, drag, scrolling, shortcut, and plain-text paste gaps below with measured results. The current helper dynamically resolves one private CoreGraphics function for window-relative input and remains independent of Codex binaries.

## REA

The tool the user remembered is [REA, Reverse Engineer Anything](https://github.com/morluto/rea). Its official README describes an MCP and CLI that connect agents to application and native-binary analysis tools. No REA command, matching agent registration, or analysis engine was found in the local locations checked initially. This does not prove it is absent from every directory or another machine.

For this investigation, `rea-agents@6.9.0` was acquired through npm's local package-runner cache. It rejected the shell's Node 26.5.0. Running its `scripts/rea.mjs` entry point with the already-installed Node 24.22.3 worked. No global REA setup or agent configuration was changed.

`rea doctor --format json` found no configured Hopper, Ghidra, IDA, or Kuna engine. `rea inspect-macho <native-service-path> --format json` successfully inspected the installed native service without launching it. This is static inspection, not full decompilation or dynamic call tracing.

The full REA record is in `evidence/rea-macho.json`. Its Evidence identity, target SHA-256, selected imports, build metadata, and demangled interface symbols are summarized in `evidence/native-summary.json`. REA's recorded limitations say imports and exports may omit stripped or toolchain-hidden symbols.

## Verified local components

The installed service is at:

```text
~/.codex/computer-use/Codex Computer Use.app/Contents/MacOS/SkyComputerUseService
```

Its SHA-256 is `1a268283d5a016751ac037dd670d4086534eb1a66d300bdc7c8ca0c7007d4c51`. REA identifies an arm64 Mach-O with a minimum macOS version of 14.4. Adjacent app bundles include `SkyComputerUseClient.app` and `CUALockScreenGuardian.app`. The user's Codex configuration points its computer-use MCP entry at the native client's `mcp` mode.

The installed JavaScript package is `@oai/sky` version 0.7.18 under:

```text
/Applications/ChatGPT.app/Contents/Resources/cua_node/lib/node_modules/@oai/sky/
```

Its shipped `dist/project/cua/sky_js/src/sky_service_rpc.js` requires a runtime object with `rpc`, then invokes its `sky` service. It throws when that trusted connection is absent. The current wrapper cannot be made independent just by importing it into a normal Node process. The MCP configuration entry and the trusted REPL RPC wrapper are two observed integration routes; their complete internal relationship was not traced.

The shipped legacy computer-use skill describes app-targeted operations, accessibility trees with element indices, tree diffs, screenshots, automatic settling waits, and clipboard restoration. The package also contains newer window-oriented API documentation. These are evidence about the installed runtime's interface and intended behavior, not evidence that every capability was exercised here.

## What the native evidence establishes

The native binary imports Accessibility functions including `AXUIElementCopyMultipleAttributeValues`, `AXUIElementPerformAction`, and `AXUIElementSetAttributeValue`. It imports `SCShareableContent` and `SCScreenshotManager`, plus XPC connection classes and functions.

Demangled exports include `ComputerUseAppController.updateSkyshot` with tree-cache, AX-diffing, and skip-screenshot parameters. They also include keyboard operations with UI-settling and return-screenshot options, and a click operation with coordinates, drag destination, duration, modifier, and cursor-animation parameters.

The exported `SystemSoftware.CGEventAPI` interface includes `postToPid`, event construction, Unicode keyboard strings, and per-process event taps. `SystemSoftware.WindowServerSPI` includes window-relative event location, background cursor updates, window capture, and window-notification operations.

These imports and interfaces support an architecture with native accessibility, window capture, app-targeted input, cached observations, and private WindowServer helpers. Symbol presence does not establish which path handles a particular action or how each private operation is implemented. No private input algorithm was recovered or copied into the new MCP.

The installed service exports lock monitoring, guardian, and auto-unlock coordinator interfaces. The [official computer-use documentation](https://learn.chatgpt.com/docs/computer-use) documents app control and OS permission requirements; it does not specify the native event-delivery algorithm. Locked operation requires more than an ordinary capture-and-click loop.

## Independent implementation

The implementation in this checkout uses its own Swift helper with public Accessibility and ScreenCaptureKit APIs, public `CGEvent.postToPid`, and a Node stdio MCP server. It has no runtime dependency on `@oai/sky`, the Codex service, a Codex login, or a particular model provider. The [official MCP SDK documentation](https://ts.sdk.modelcontextprotocol.io/server) describes the stdio transport used here.

Reading AX attributes in batches avoids an IPC call for every individual attribute. Returning tree diffs and making images optional reduces observation payloads. `batch` reduces agent-to-tool round trips. These choices address sources of overhead visible in the installed interfaces, but do not establish equal end-to-end performance.

During the first test the Mac was locked. Ordinary AX queries returned misleading application-root objects where windows were expected. After the user unlocked the Mac, the same test obtained the correct controls and passed. The helper now checks the observed session-lock dictionary key and returns `SESSION_LOCKED`. That key is a host diagnostic, not a documented stable Apple API contract.

Through an actual MCP stdio client, the live fixture verifies native field editing, AX button presses, background typing with Polish characters and an emoji, AX text selection and replacement, coordinate hit-test clicks, tree diffs, stale-reference rejection, bounds rejection, foreground preservation, and PNG capture. The test owns and closes its native fixture app. The fixture advertised `AXScrollDownByPage`, but attempting it returned AXError -25205. That error is propagated and scrolling is not counted as verified.

Raw process-targeted mouse events were dispatched successfully but did not activate the fixture's button. Adding the public window-under-pointer fields did not fix that. Coordinate hit-testing followed by AXPress does work. This is a concrete reason not to claim Codex-equivalent canvas or background pointer support. Key and mouse delivery must be assessed separately.

## Remaining work for parity

The largest unresolved control problem is reliable pointer delivery to background windows without accessible controls. That requires further analysis and app-by-app testing. Background Unicode typing worked, but Cmd+A did not select all in the fixture. An explicit AX text-selection operation followed by typing provides an alternative and is tested separately. Other gaps are browser DOM/CDP control, rich paste and clipboard restoration, drag, adaptive settling, app leases across agent processes, locked operation, and cross-platform support.

No head-to-head benchmark against Codex was run. Native fixture success does not establish reliability in Electron, Office, canvas apps, games, or privileged UI. Agent reasoning speed, model quality, task decomposition, permissions, and tool latency all affect overall efficiency. Identical tools alone do not make different models equally capable.

A useful next benchmark would run the same authorized tasks with the same model, UI seed, and completion criteria in both systems, then record success rate, elapsed time, action count, and observation size. That benchmark has not been performed. This checkout is a working, independently implemented prototype and an investigation starting point, not a finished Codex clone.
