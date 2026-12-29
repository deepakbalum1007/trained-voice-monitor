# Trained Voice Monitor

A small Verilog voice monitor using a trained GRU model. The project includes the RTL, trained model data, and a testbench.

## Run the test

You need Cadence `irun` installed. From the project folder, run:

```sh
cd testdata
irun -gui -access +rwc -top trained_voice_monitor_tb +incdir+../rtl ../rtl/gru_core.v ../rtl/average_alert.v ../rtl/voice_monitor.v trained_voice_monitor_tb.v
```

Then enter `run` in the simulator console.

The speech-derived input file `rtl_features.hex` is not included in this public repository. Add that file locally before running the test, and use the matching model and expected-result files from the same run. A successful run prints `PASS` messages for the model comparison and monitor checks.

## Folders

- `rtl/` — Verilog design files
- `testdata/` — testbench, model weights, biases, and expected results
- `scripts/` — synthesis and physical design scripts

The test checks one short feature sequence. It does not establish performance for longer streams or physical chip timing, area, or power.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).
