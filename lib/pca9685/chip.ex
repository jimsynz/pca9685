defmodule PCA9685.Chip do
  @moduledoc """
  Wafer connection for PCA9685 16-channel, 12-bit PWM driver.

  This module implements the `Wafer.Conn` behaviour and provides low-level
  access to the PCA9685 device over I2C.
  """

  use Wafer.Registers
  @behaviour Wafer.Conn

  @derive [Wafer.Chip, Wafer.I2C, Wafer.Release]
  defstruct [:conn]

  alias Wafer.Chip
  alias Wafer.Driver.Circuits.I2C, as: I2CDriver
  import Bitwise
  import PCA9685.Guards
  require Logger

  @led0_on_l_addr 0x06
  @led0_off_h_addr 0x09
  @all_led_on_l_addr 0xFA
  @all_led_off_h_addr 0xFD

  @led_full_off 0x10

  @ai 0x20
  @sleep 0x10
  @allcall 0x01
  @outdrv 0x04

  defregister(:mode1, 0x00, :rw)
  defregister(:mode2, 0x01, :rw)
  defregister(:prescale, 0xFE, :rw)

  @type t :: %__MODULE__{conn: I2CDriver.t()}

  @impl Wafer.Conn
  def acquire(opts) when is_list(opts) do
    bus = Keyword.fetch!(opts, :bus)
    address = Keyword.get(opts, :address, 0x40)

    with {:ok, conn} <- I2CDriver.acquire(bus_name: bus, address: address, force: true) do
      {:ok, %__MODULE__{conn: conn}}
    end
  end

  @doc """
  Initialise the PCA9685 device with every channel fully off.

  The full-OFF bit is set before the chip is woken or its frequency changed, so
  a chip that was already running stops pulsing straight away. Each channel
  stays off until it is next set.
  """
  @spec initialize(t(), frequency :: pos_integer(), oscillator_freq :: pos_integer()) ::
          {:ok, t()} | {:error, term()}
  def initialize(%__MODULE__{} = chip, freq_hz, oscillator_freq \\ 25_000_000)
      when is_valid_pwm_frequency(freq_hz) do
    with {:ok, chip} <- set_all_full_off(chip),
         {:ok, chip} <- write_mode2(chip, <<@outdrv>>),
         {:ok, chip} <- write_mode1(chip, <<@ai ||| @allcall>>),
         :ok <- :timer.sleep(5),
         {:ok, <<mode1>>} <- read_mode1(chip),
         {:ok, chip} <- write_mode1(chip, <<mode1 &&& Bitwise.bnot(@sleep)>>),
         :ok <- :timer.sleep(5) do
      set_pwm_frequency(chip, freq_hz, oscillator_freq)
    end
  end

  @doc """
  Set the PWM frequency in Hz.
  """
  @spec set_pwm_frequency(t(), pos_integer(), oscillator_freq :: pos_integer()) ::
          {:ok, t()} | {:error, term()}
  def set_pwm_frequency(chip, freq_hz, oscillator_freq \\ 25_000_000)

  def set_pwm_frequency(%__MODULE__{} = chip, freq_hz, oscillator_freq)
      when is_valid_pwm_frequency(freq_hz) do
    prescale = calculate_prescale(freq_hz, oscillator_freq)

    Logger.debug("Setting PWM frequency to #{freq_hz}hz")
    Logger.debug("Final pre-scale: #{prescale}")

    with {:ok, <<old_mode>>} <- read_mode1(chip),
         new_mode = (old_mode &&& 0x7F) ||| 0x10,
         {:ok, chip} <- write_mode1(chip, <<new_mode>>),
         {:ok, chip} <- write_prescale(chip, <<prescale>>),
         {:ok, chip} <- write_mode1(chip, <<old_mode>>),
         :ok <- :timer.sleep(5) do
      write_mode1(chip, <<old_mode ||| 0x80>>)
    end
  end

  def set_pwm_frequency(_chip, hz, _oscillator_freq),
    do: {:error, "#{hz}hz is outside available range."}

  @doc """
  Set a specific channel's PWM duty cycle.

  The datasheet says the ON and OFF counts should never be equal, so equal
  counts turn the channel fully off instead (see `set_channel_full_off/2`).
  """
  @spec set_channel_pwm(t(), channel :: 0..15, on :: 0..4095, off :: 0..4095) ::
          {:ok, t()} | {:error, term()}
  def set_channel_pwm(%__MODULE__{} = chip, channel, count, count)
      when is_valid_channel(channel) and is_valid_duty_cycle(count),
      do: set_channel_full_off(chip, channel)

  def set_channel_pwm(%__MODULE__{} = chip, channel, on, off)
      when is_valid_channel(channel) and is_valid_duty_cycle(on) and is_valid_duty_cycle(off) do
    base_addr = @led0_on_l_addr + 4 * channel
    write_led_registers(chip, base_addr, on, off)
  end

  def set_channel_pwm(_chip, _channel, _on, _off),
    do: {:error, "Invalid channel or duty cycle."}

  @doc """
  Read a specific channel's PWM duty cycle.

  The counts are read as the registers hold them, so a channel that is fully
  off has bit 12 (`0x1000`) of its OFF count set, and one that is fully on has
  bit 12 of its ON count set.
  """
  @spec get_channel_pwm(t(), channel :: 0..15) ::
          {:ok, {on :: 0..8191, off :: 0..8191}} | {:error, term()}
  def get_channel_pwm(%__MODULE__{} = chip, channel) when is_valid_channel(channel) do
    base_addr = @led0_on_l_addr + 4 * channel
    read_led_registers(chip, base_addr)
  end

  def get_channel_pwm(_chip, _channel),
    do: {:error, "Invalid channel."}

  @doc """
  Set all channels to the same PWM duty cycle.

  Equal ON and OFF counts turn every channel fully off instead, as in
  `set_channel_pwm/4`.
  """
  @spec set_all_pwm(t(), on :: 0..4095, off :: 0..4095) :: {:ok, t()} | {:error, term()}
  def set_all_pwm(%__MODULE__{} = chip, count, count) when is_valid_duty_cycle(count),
    do: set_all_full_off(chip)

  def set_all_pwm(%__MODULE__{} = chip, on, off)
      when is_valid_duty_cycle(on) and is_valid_duty_cycle(off) do
    write_led_registers(chip, @all_led_on_l_addr, on, off)
  end

  def set_all_pwm(_chip, _on, _off), do: {:error, "Invalid PWM values."}

  @doc """
  Turn a channel fully off.

  Sets the full-OFF bit in the channel's `LEDn_OFF_H` register, which holds the
  output low whatever its ON and OFF counts are. The next write of counts to
  the channel clears it.
  """
  @spec set_channel_full_off(t(), channel :: 0..15) :: {:ok, t()} | {:error, term()}
  def set_channel_full_off(%__MODULE__{} = chip, channel) when is_valid_channel(channel),
    do: Chip.write_register(chip, @led0_off_h_addr + 4 * channel, <<@led_full_off>>)

  def set_channel_full_off(_chip, _channel), do: {:error, "Invalid channel."}

  @doc """
  Turn every channel fully off.

  Sets the full-OFF bit in the `ALL_LED_OFF_H` register, which the datasheet
  gives as the fastest way to shut every output down. Each channel stays off
  until counts are next written to it.
  """
  @spec set_all_full_off(t()) :: {:ok, t()} | {:error, term()}
  def set_all_full_off(%__MODULE__{} = chip),
    do: Chip.write_register(chip, @all_led_off_h_addr, <<@led_full_off>>)

  @doc """
  Read all channels' PWM duty cycles, as `get_channel_pwm/2` reads each one.
  """
  @spec get_all_pwm(t()) :: {:ok, list({on :: 0..8191, off :: 0..8191})} | {:error, term()}
  def get_all_pwm(%__MODULE__{} = chip) do
    results =
      Enum.reduce_while(0..15, [], fn channel, acc ->
        case get_channel_pwm(chip, channel) do
          {:ok, values} -> {:cont, [values | acc]}
          {:error, _} = error -> {:halt, error}
        end
      end)

    case results do
      {:error, _} = error -> error
      channels -> {:ok, Enum.reverse(channels)}
    end
  end

  defp write_led_registers(%__MODULE__{} = chip, base_addr, on, off) do
    data = <<on &&& 0xFF, on >>> 8, off &&& 0xFF, off >>> 8>>
    Chip.write_register(chip, base_addr, data)
  end

  defp read_led_registers(%__MODULE__{} = chip, base_addr) do
    with {:ok, <<on_l, on_h, off_l, off_h>>} <- Chip.read_register(chip, base_addr, 4) do
      on = on_l ||| on_h <<< 8
      off = off_l ||| off_h <<< 8
      {:ok, {on, off}}
    end
  end

  defp calculate_prescale(freq_hz, oscillator_freq) do
    prescale = oscillator_freq / 4096.0 / freq_hz - 1
    round(prescale + 0.5)
  end
end
