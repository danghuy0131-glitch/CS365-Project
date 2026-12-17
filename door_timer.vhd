-- ============================================================
-- door_timer.vhd
-- A simple "hold" timer. While 'enable' is high it counts clock
-- cycles; 'done' goes high on the last cycle of the count.
-- When 'enable' is low the counter is held at 0.
-- The controller uses TWO copies of this entity:
--   * one for how long the door stays open
--   * one for how long the cabin takes to travel one floor
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity door_timer is
  generic (
    HOLD_CYCLES : positive := 5   -- how many clock cycles to count (small, so waveforms are easy to read)
  );
  port (
    clk    : in  std_logic;
    rst    : in  std_logic;       -- synchronous, active high
    enable : in  std_logic;       -- '1' = count, '0' = reset counter to 0
    done   : out std_logic        -- '1' during the last counted cycle
  );
end entity door_timer;

architecture rtl of door_timer is
  -- Counts from 0 up to HOLD_CYCLES-1
  signal count : integer range 0 to HOLD_CYCLES - 1 := 0;
begin

  -- Counter: runs only while enable = '1'
  count_proc : process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        count <= 0;
      elsif enable = '0' then
        count <= 0;                        -- not enabled: stay at 0
      elsif count < HOLD_CYCLES - 1 then
        count <= count + 1;                -- still counting
      end if;                              -- else: hold at the last value
    end if;
  end process count_proc;

  -- 'done' is high on the last count while enabled
  done <= '1' when (enable = '1' and count = HOLD_CYCLES - 1) else '0';

end architecture rtl;
