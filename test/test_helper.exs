Application.ensure_all_started(:mimic)

Mimic.copy(PCA9685.Chip)
Mimic.copy(Wafer.Chip.Wafer.Driver.Fake)
Mimic.copy(Wafer.Driver.Circuits.GPIO)
Mimic.copy(Wafer.GPIO.Wafer.Driver.Fake)
Mimic.copy(Wafer.Release.Wafer.Driver.Fake)

ExUnit.start()
