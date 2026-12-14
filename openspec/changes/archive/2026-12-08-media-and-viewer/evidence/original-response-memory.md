# Original response memory

On Windows, a stdio client opened the console with `dart run`, initialized it, and called `media_original` for a 33,554,432-byte member in a temporary library. The source file was deleted before the call. The reply had 44,739,244 base64 characters in `structuredContent.data.dataBase64` and 44,740,051 characters on the wire before the newline. The text contained the digest and no base64. The client checked the preserved digest, decoded byte count, and first and last bytes. The console exited with code 0.

PowerShell `Get-Process` read `WorkingSet64` and `PeakWorkingSet64` for the console VM and its `dart` launcher after initialization and after receiving the complete reply.

| Process | Sample | Working set (bytes) | Peak working set (bytes) |
|---|---|---:|---:|
| `dartvm` | After initialization | 695,537,664 | 903,786,496 |
| `dartvm` | After original reply | 862,715,904 | 903,786,496 |
| `dart` launcher | Both samples | 50,978,816 | 55,951,360 |

The VM's lifetime peak included startup and was already set before the read. The two samples show a 167,178,240-byte increase in resident memory; they do not isolate the request's peak or profile the packaged executable. The flush-admission and reply-shape tests use protocol events, not memory or timing thresholds.
