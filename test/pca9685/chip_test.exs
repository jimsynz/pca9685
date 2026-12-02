defmodule PCA9685.ChipTest do
  use ExUnit.Case, async: false
  use Mimic

  alias PCA9685.Chip
  alias Wafer.Chip.Wafer.Driver.Fake, as: FakeRegisters

  setup :set_mimic_global
  setup :verify_on_exit!

  setup do
    test_pid = self()

    FakeRegisters
    |> stub(:write_register, fn conn, address, data ->
      send(test_pid, {:write, address, data})
      {:ok, conn}
    end)

    {:ok, chip: %Chip{conn: %Wafer.Driver.Fake{}}}
  end

  describe "initialize/3" do
    test "turns every channel fully off before anything else", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.initialize(chip, 50)

      assert_received {:write, first_address, first_data}
      assert {first_address, first_data} == {0xFD, <<0x10>>}
    end

    test "doesn't write equal ON and OFF counts to every channel", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.initialize(chip, 50)

      refute_received {:write, 0xFA, _}
    end

    test "stops at the first I2C error", %{chip: chip} do
      stub(FakeRegisters, :write_register, fn _conn, _address, _data -> {:error, :enxio} end)

      assert {:error, :enxio} = Chip.initialize(chip, 50)
    end
  end

  describe "set_channel_pwm/4" do
    test "writes the ON and OFF counts to the channel's registers", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.set_channel_pwm(chip, 2, 0, 305)
      assert_received {:write, 0x0E, <<0x00, 0x00, 0x31, 0x01>>}
    end

    test "turns the channel fully off instead of writing equal counts", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.set_channel_pwm(chip, 2, 0, 0)
      assert_received {:write, 0x11, <<0x10>>}

      assert {:ok, %Chip{}} = Chip.set_channel_pwm(chip, 2, 305, 305)
      assert_received {:write, 0x11, <<0x10>>}

      refute_received {:write, 0x0E, _}
    end
  end

  describe "set_all_pwm/3" do
    test "writes the ON and OFF counts to the ALL_LED registers", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.set_all_pwm(chip, 0, 305)
      assert_received {:write, 0xFA, <<0x00, 0x00, 0x31, 0x01>>}
    end

    test "turns every channel fully off instead of writing equal counts", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.set_all_pwm(chip, 0, 0)
      assert_received {:write, 0xFD, <<0x10>>}

      refute_received {:write, 0xFA, _}
    end
  end

  describe "set_channel_full_off/2" do
    test "sets the full-OFF bit in the channel's LEDn_OFF_H register", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.set_channel_full_off(chip, 0)
      assert_received {:write, 0x09, <<0x10>>}

      assert {:ok, %Chip{}} = Chip.set_channel_full_off(chip, 15)
      assert_received {:write, 0x45, <<0x10>>}
    end

    test "returns an error for an invalid channel", %{chip: chip} do
      assert {:error, _} = Chip.set_channel_full_off(chip, 16)
      refute_received {:write, _, _}
    end

    test "returns the I2C error when the write fails", %{chip: chip} do
      stub(FakeRegisters, :write_register, fn _conn, _address, _data -> {:error, :enxio} end)

      assert {:error, :enxio} = Chip.set_channel_full_off(chip, 0)
    end
  end

  describe "set_all_full_off/1" do
    test "sets the full-OFF bit in the ALL_LED_OFF_H register", %{chip: chip} do
      assert {:ok, %Chip{}} = Chip.set_all_full_off(chip)
      assert_received {:write, 0xFD, <<0x10>>}
    end

    test "returns the I2C error when the write fails", %{chip: chip} do
      stub(FakeRegisters, :write_register, fn _conn, _address, _data -> {:error, :enxio} end)

      assert {:error, :enxio} = Chip.set_all_full_off(chip)
    end
  end
end
