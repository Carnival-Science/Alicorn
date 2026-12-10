# Independent TestUI replay

These files are the evaluator's tests, separate from either agent's app tests.
They are preserved to make the maintained replay reproducible. They use only
public TestUI, focus, key lookup, accessibility snapshot and application APIs
except where a trial app itself contains an internal access. The B app's
`rt.focused` dependency is intentionally retained in its frozen source and
recorded as unsupported.

## Replay

1. Extract the exact consumer source archive from the #307 record and install
   the official Odin `dev-2026-12-nightly:709b1cf` SDK.
2. Start with one of `a-maintained/` or `b-maintained/`. Copy that snapshot into
   a clean consumer directory with `vendor/alicorn` pointing to the extracted
   candidate. Copy these three `.odin` files into that app directory.
3. Keep `TRIAL_MAINTENANCE :: true` in `acceptance_test.odin`. Use the
   matching adapter (`a_adapter_test.odin` or `b_adapter_test.odin`).
4. Run `ALICORN_ODIN=/path/to/odin ./vendor/alicorn/tools/test.sh .`.

The maintained runs report 9 total tests for A and 10 for B. Both intentionally
exit nonzero: A misses End-to-Stereo while Mono is focused and menu role
semantics; B starts in Mono and lacks menu/dialog semantics. The original app
suite passes before these independent failures are added.

`logs/` contains the captured initial and maintained runs, plus A's duplicate
identity and explicit-wake probes. The timing is exploratory TestUI data, not a
physical performance benchmark.
