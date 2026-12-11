# Raw trial 2 logs

`trial-2-raw-logs.tar.gz` contains the original stdout/stderr files without
normalization. Verify its digest with `shasum -a 256 -c trial-2-raw-logs.sha256`. It includes the two maintained independent replays, the
single-thread Condition A replay, the instrumented Condition A menu-scope
probe, replay of the original trial applications, each maintained app's
check/test/build output, and the integrated repository test/check output.

Extract with:

```sh
tar -xzf trial-2-raw-logs.tar.gz
```
