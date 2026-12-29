# Trained Voice Monitor

A small Verilog voice monitor using a trained GRU model. The project includes the RTL, trained model data, and a testbench.

## Run the test

You need Cadence `irun` installed. From the project folder, run:

```sh
cd testdata
irun -gui -access +rwc -top trained_voice_monitor_tb +incdir+../rtl ../rtl/gru_core.v ../rtl/average_alert.v ../rtl/voice_monitor.v trained_voice_monitor_tb.v
```

Then enter `run` in the simulator console.

A successful run prints `PASS` messages for the model comparison and monitor checks. The test data files must stay together because they come from the same model run.

## Folders

- `rtl/` — Verilog design files
- `testdata/` — testbench and matching model and input data
- `scripts/` — synthesis and physical design scripts

The test checks one short feature sequence. It does not establish performance for longer streams or physical chip timing, area, or power.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).
