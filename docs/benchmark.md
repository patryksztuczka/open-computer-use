# Background computer-use comparison

Run on 2026-11-13 on this Mac. The independent open implementation and the installed Codex implementation each passed **24 of 24 scripted checks**, across three fresh-fixture trials. All six scripted trials recorded zero foreground-app changes and zero physical-cursor displacement in a separate 20ms sampling process.

## Scripted tool measurements

Each timed task includes its action and a fresh observation with a screenshot. Launch, initial observation warmup, and the independent oracle delay are excluded. Values are medians of three runs in milliseconds; lower is better. The open side used a real MCP stdio client. The native side used the installed service through the trusted Codex Node REPL. Native defaults produced JPEG screenshots at a different resolution from the open PNG defaults, so these are shipped-default measurements, not an image-normalized speed claim.

| Task | Codex native, ms | Open MCP, ms |
| --- | ---: | ---: |
| observe | 40 | 87 |
| set text | 891 | 234 |
| raw canvas click | 538 | 272 |
| raw canvas drag | 494 | 439 |
| raw right click | 538 | 236 |
| select-all shortcut and type | 622 | 522 |
| document scroll | 467 | 231 |
| clipboard paste | 668 | 450 |

The native side was faster for observation-only calls. The open side was faster for several action-plus-observation tasks in this fixture. Three repetitions and one fixture do not establish a general speed advantage or equal desktop reliability. The raw ranges are retained in [the summary](../evidence/benchmark-summary.json).

## Agent pilots

A fresh Codex agent used instrumented native Sky calls. A Claude Code agent used the open MCP tools directly, loaded from the project-local MCP registration. Neither was permitted to inspect fixture source or the independent oracle. The evaluator scored the app's own state file after the agents finished. Both passed all six outcome checks: exact input text, count 3, canvas clicks 2, drag 1, right-click 1, and a document scroll of at least one text-line height. Both retained the user's foreground app and cursor position according to the independent witness.

| Agent and interface | Outcomes | Interface calls | First-to-last tool span |
| --- | --- | ---: | ---: |
| Codex, native control | 6/6 | 11 | 100.0 s |
| Claude Sonnet 5.5, open MCP | 6/6 | 6 | 12.4 s |

These spans include reasoning gaps between UI calls, but exclude model startup and preparation before the first call. They are **not a fair model-speed ranking**. Codex requested a coordinate clarification because its screenshot did not expose window origin and an older interface description conflicted with empirically observed coordinates. The evaluator supplied the measured window bounds and pixel scale. Claude received the same fixed bounds in its initial brief; its MCP also returns explicit bounds. Claude's first batch was rejected before mutation because it omitted snapshot tokens, then it corrected that request. It also made a second small scroll to change the first visible line. Interface calls are not primitive action counts because the open MCP exposes batches.

The native agent inherited the parent configuration of gpt-6.1-sol with xhigh reasoning; its own context did not expose the exact model ID. The Claude provider reported claude-sonnet-5-5 with high effort. An earlier Claude attempt was excluded because its first call returned SESSION_LOCKED before any UI change. The successful trial ran after the user unlocked the Mac. A temporary, time-limited display-sleep assertion kept the display awake during that retry and was released afterward. It did not unlock the Mac or change security settings.

## What is now verified

The open helper delivers background raw pointer events to a custom-drawn view, including click, right-click, drag, and wheel events. It also scrolls an actual text document. It supports focus, Select All through AX selection where available, Unicode typing, exact text selection, and clipboard-free plain-text insertion. Indexed AX controls and window screenshots remain supported.

The raw pointer route uses public process-targeted events with AppKit window metadata and the dynamically resolved private CGEventSetWindowLocation function. A missing symbol produces BACKGROUND_UNAVAILABLE. It does not load or wrap the Codex binary. The observed event-routing mechanism is consistent with the [public axcli research](https://github.com/andelf/axcli) and the [WebKit SPI declaration](https://github.com/WebKit/WebKit/blob/main/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h). The axcli revision inspected was ce6ef8e65d210fbcf4f8d3d8d8d4bbeda5d2fde6. The implementation here was written independently rather than copied from that project.

## Remaining limits

Locked operation remains unsupported. [OpenAI documents](https://learn.chatgpt.com/docs/computer-use) an authorization-plugin integration that temporarily unlocks the Mac while preserving locked-screen protections. This helper does not install that component or automate authentication. Rich clipboard paste dispatch exists but its delivery is unverified; the verified plain-text path uses AX insertion without touching the clipboard. Arbitrary apps, menus, canvas frameworks, multiple windows, browser DOM/CDP control, cross-process app leases, adaptive loading detection, and Windows/Linux need further testing or implementation.

The fixture advertised AXScrollDownByPage but rejected that AX operation; this is retained as a known failure. The successful document scroll uses a separate routed wheel event. Cursor/foreground sampling has 20ms resolution, and human activity could affect those measurements.

## Reproduce and inspect

- [Common scripted tasks](../bench/tool-suite.mjs) and [open runner](../bench/run-open.mjs). Run `node bench/run-open.mjs 3` after granting macOS permissions.
- [Native adapter](../bench/native-adapter.mjs), executed inside Codex's trusted Node REPL. Standalone legacy native MCP mode returned bootstrapTimedOut; measurements used the working trusted runtime.
- [Agent task](../bench/agent-task.txt), [fixture oracle](../test/Fixture.swift), and [independent desktop witness](../bench/Witness.swift).
- [Native tool results](../evidence/codex-native-tool-benchmark.json) and [open tool results](../evidence/open-mcp-tool-benchmark.json).
- [Native agent result](../evidence/codex-native-agent-result.json) and [Claude agent result](../evidence/claude-open-agent-result.json), with separate JSONL interface audits.
- [Original investigation](investigation.md) records the first prototype's gaps. Those historical gaps are superseded by the verified follow-up above.
