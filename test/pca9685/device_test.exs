defmodule PCA9685.DeviceTest do
  use ExUnit.Case, async: false
  use Mimic

  alias PCA9685.{Chip, Device}

  setup :set_mimic_global
  setup :verify_on_exit!

  describe "pulse_width/3" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "converts microseconds to PWM ticks at 50Hz", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, ticks ->
        # At 50Hz with 25MHz oscillator:
        # prescale = round(25_000_000 / 4096 / 50 - 1 + 0.5) = 122
        # pulselength_us = 1_000_000 * 123 / 25_000_000 = 4.92µs per tick
        # 1500µs / 4.92 = 304.878... rounds to 305
        assert ticks == 305
        {:ok, chip}
      end)

      assert :ok = Device.pulse_width(pid, 0, 1500)
    end

    test "converts 1000µs (servo min) correctly", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, ticks ->
        # 1000µs / 4.92 = 203.25... rounds to 203
        assert ticks == 203
        {:ok, chip}
      end)

      assert :ok = Device.pulse_width(pid, 0, 1000)
    end

    test "converts 2000µs (servo max) correctly", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, ticks ->
        # 2000µs / 4.92 = 406.50... rounds to 407
        assert ticks == 407
        {:ok, chip}
      end)

      assert :ok = Device.pulse_width(pid, 0, 2000)
    end

    test "respects custom oscillator frequency", %{chip: chip} do
      # Using a 26MHz oscillator instead of 25MHz
      {:ok, pid} =
        Device.start_link(
          bus: "i2c-1",
          address: 0x40,
          pwm_freq: 50,
          oscillator_freq: 26_000_000
        )

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, ticks ->
        # prescale = round(26_000_000 / 4096 / 50 - 1 + 0.5) = 126
        # pulselength_us = 1_000_000 * 127 / 26_000_000 = 4.8846µs per tick
        # 1500µs / 4.8846 = 307.08... rounds to 307
        assert ticks == 307
        {:ok, chip}
      end)

      assert :ok = Device.pulse_width(pid, 0, 1500)
    end

    test "works with different PWM frequencies", %{chip: chip} do
      # 60Hz is common for some servo applications
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 60)

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, ticks ->
        # prescale = round(25_000_000 / 4096 / 60 - 1 + 0.5) = 101
        # pulselength_us = 1_000_000 * 102 / 25_000_000 = 4.08µs per tick
        # 1500µs / 4.08 = 367.6... rounds to 368
        assert ticks == 368
        {:ok, chip}
      end)

      assert :ok = Device.pulse_width(pid, 0, 1500)
    end

    test "clamps ticks to maximum of 4095", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, ticks ->
        # Very large pulse width should be clamped to 4095
        assert ticks == 4095
        {:ok, chip}
      end)

      # 100,000µs would be way more than 4095 ticks
      assert :ok = Device.pulse_width(pid, 0, 100_000)
    end

    test "works on all channels 0-15", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      for channel <- 0..15 do
        Chip
        |> expect(:set_channel_pwm, fn ^chip, ^channel, 0, _ticks ->
          {:ok, chip}
        end)

        assert :ok = Device.pulse_width(pid, channel, 1500)
      end
    end

    test "returns the I2C error when the write fails" do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:set_channel_pwm, fn _chip, 0, 0, _ticks -> {:error, :enxio} end)

      assert {:error, :enxio} = Device.pulse_width(pid, 0, 1500)
    end

    test "returns error for invalid channel" do
      assert {:error, _} = Device.pulse_width(self(), 16, 1500)
      assert {:error, _} = Device.pulse_width(self(), -1, 1500)
    end

    test "returns error for invalid pulse width" do
      assert {:error, _} = Device.pulse_width(self(), 0, 0)
      assert {:error, _} = Device.pulse_width(self(), 0, -100)
    end
  end

  describe "get_channel/2" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "reads channel PWM values", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:get_channel_pwm, fn ^chip, 0 -> {:ok, {0, 305}} end)

      assert {:ok, {0, 305}} = Device.get_channel(pid, 0)
    end

    test "returns error for invalid channel" do
      assert {:error, _} = Device.get_channel(self(), 16)
      assert {:error, _} = Device.get_channel(self(), -1)
    end
  end

  describe "get_all/1" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "reads all channel PWM values", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      expected = for _ <- 0..15, do: {0, 305}

      Chip
      |> expect(:get_all_pwm, fn ^chip -> {:ok, expected} end)

      assert {:ok, ^expected} = Device.get_all(pid)
    end
  end

  describe "get_pulse_width/2" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "converts ticks back to microseconds", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:get_channel_pwm, fn ^chip, 0 -> {:ok, {0, 305}} end)

      # 305 ticks * 4.92µs/tick = 1500.6µs, rounds to 1501
      assert {:ok, microseconds} = Device.get_pulse_width(pid, 0)
      assert microseconds in 1499..1501
    end

    test "is zero for a channel that is fully off", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      Chip
      |> expect(:get_channel_pwm, fn ^chip, 0 -> {:ok, {0, 0x1000}} end)

      assert {:ok, 0} = Device.get_pulse_width(pid, 0)
    end

    test "round-trips with pulse_width/3", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40, pwm_freq: 50)

      # Set 1500µs, which becomes 305 ticks
      Chip
      |> expect(:set_channel_pwm, fn ^chip, 0, 0, 305 -> {:ok, chip} end)

      assert :ok = Device.pulse_width(pid, 0, 1500)

      # Read back should give approximately 1500µs
      Chip
      |> expect(:get_channel_pwm, fn ^chip, 0 -> {:ok, {0, 305}} end)

      assert {:ok, microseconds} = Device.get_pulse_width(pid, 0)
      assert microseconds in 1499..1501
    end

    test "returns error for invalid channel" do
      assert {:error, _} = Device.get_pulse_width(self(), 16)
      assert {:error, _} = Device.get_pulse_width(self(), -1)
    end
  end

  describe "channel/4" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "sets the channel's ON and OFF counts", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_channel_pwm, fn ^chip, 3, 0, 2048 -> {:ok, chip} end)

      assert :ok = Device.channel(pid, 3, 0, 2048)
    end

    test "returns the I2C error when the write fails" do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_channel_pwm, fn _chip, 3, 0, 2048 -> {:error, :enxio} end)

      assert {:error, :enxio} = Device.channel(pid, 3, 0, 2048)
    end
  end

  describe "all/3" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "sets every channel's ON and OFF counts", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_all_pwm, fn ^chip, 0, 2048 -> {:ok, chip} end)

      assert :ok = Device.all(pid, 0, 2048)
    end

    test "returns the I2C error when the write fails" do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_all_pwm, fn _chip, 0, 2048 -> {:error, :enxio} end)

      assert {:error, :enxio} = Device.all(pid, 0, 2048)
    end
  end

  describe "channel_off/2" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "turns the channel fully off", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_channel_full_off, fn ^chip, 3 -> {:ok, chip} end)

      assert :ok = Device.channel_off(pid, 3)
    end

    test "returns the I2C error when the write fails" do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_channel_full_off, fn _chip, 3 -> {:error, :enxio} end)

      assert {:error, :enxio} = Device.channel_off(pid, 3)
    end

    test "returns error for invalid channel" do
      assert {:error, _} = Device.channel_off(self(), 16)
      assert {:error, _} = Device.channel_off(self(), -1)
    end
  end

  describe "all_off/1" do
    setup do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      {:ok, chip: chip}
    end

    test "turns every channel fully off", %{chip: chip} do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_all_full_off, fn ^chip -> {:ok, chip} end)

      assert :ok = Device.all_off(pid)
    end

    test "returns the I2C error when the write fails" do
      {:ok, pid} = Device.start_link(bus: "i2c-1", address: 0x40)

      Chip
      |> expect(:set_all_full_off, fn _chip -> {:error, :enxio} end)

      assert {:error, :enxio} = Device.all_off(pid)
    end
  end

  describe "output enable pin" do
    setup do
      test_pid = self()
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)
      |> stub(:initialize, fn chip, _freq, _osc -> {:ok, chip} end)

      Wafer.Driver.Circuits.GPIO
      |> stub(:acquire, fn opts ->
        send(test_pid, {:oe_acquired, opts})
        {:ok, %Wafer.Driver.Fake{opts: :oe}}
      end)

      Wafer.GPIO.Wafer.Driver.Fake
      |> stub(:write, fn conn, value ->
        send(test_pid, {:oe_written, value})
        {:ok, conn}
      end)

      Wafer.Release.Wafer.Driver.Fake
      |> stub(:release, fn conn ->
        send(test_pid, {:released, conn.opts})
        :ok
      end)

      :ok
    end

    test "is driven low, enabling outputs, on open by default" do
      {:ok, _pid} = Device.start_link(bus: "i2c-1", address: 0x40, oe_pin: 17)

      assert_received {:oe_acquired, opts}
      assert opts[:pin] == 17
      assert opts[:initial_value] == 0
      assert_received {:oe_written, 0}
      refute_received {:oe_written, 1}
    end

    test "is opened high, disabling outputs, with `output_enabled: false`" do
      {:ok, _pid} =
        Device.start_link(bus: "i2c-1", address: 0x40, oe_pin: 17, output_enabled: false)

      assert_received {:oe_acquired, opts}
      assert opts[:initial_value] == 1
      assert_received {:oe_written, 1}
      refute_received {:oe_written, 0}
    end

    test "is driven low by `output_enable/1` after opening disabled" do
      {:ok, pid} =
        Device.start_link(bus: "i2c-1", address: 0x40, oe_pin: 17, output_enabled: false)

      assert_received {:oe_written, 1}

      assert :ok = Device.output_enable(pid)
      assert_received {:oe_written, 0}
    end

    test "is left high and released when a device opened disabled is stopped" do
      {:ok, pid} =
        Device.start_link(bus: "i2c-1", address: 0x40, oe_pin: 17, output_enabled: false)

      assert_received {:oe_written, 1}

      assert :ok = PCA9685.release(pid)

      assert_received {:oe_written, 1}
      assert_received {:released, :oe}
      refute_received {:oe_written, 0}
    end

    test "`output_enabled: false` without an `oe_pin` fails to start" do
      Process.flag(:trap_exit, true)

      assert {:error, reason} =
               Device.start_link(bus: "i2c-1", address: 0x40, output_enabled: false)

      assert reason =~ "oe_pin"
    end
  end

  describe "oscillator_freq configuration" do
    test "defaults to 25MHz" do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)

      Chip
      |> expect(:initialize, fn ^chip, 50, 25_000_000 ->
        {:ok, chip}
      end)

      {:ok, _pid} = Device.start_link(bus: "i2c-1", address: 0x40)
    end

    test "can be configured" do
      chip = %Chip{conn: %Wafer.Driver.Fake{}}

      Chip
      |> stub(:acquire, fn _opts -> {:ok, chip} end)

      Chip
      |> expect(:initialize, fn ^chip, 50, 27_000_000 ->
        {:ok, chip}
      end)

      {:ok, _pid} =
        Device.start_link(
          bus: "i2c-1",
          address: 0x40,
          oscillator_freq: 27_000_000
        )
    end
  end
end
