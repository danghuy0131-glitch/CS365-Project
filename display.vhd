-- ============================================================
-- display.vhd
-- Turns the current floor number into display signals:
--   floor_led : one LED per floor (one-hot), '1' = lit
--   floor_seg : 7-segment pattern, order (6..0) = g f e d c b a, '1' = lit
-- Purely combinational (no clock needed).
-- Floor numbers are matched as 2-bit patterns: "00"=0, "01"=1, "10"=2, "11"=3.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity display is
  port (
    current_floor : in  std_logic_vector(1 downto 0);  -- 0 to 3
    floor_led     : out std_logic_vector(3 downto 0);
    floor_seg     : out std_logic_vector(6 downto 0)
  );
end entity display;

architecture rtl of display is
begin

  process (current_floor)
  begin
    case current_floor is
      when "00" =>
        floor_led <= "0001";
        floor_seg <= "0111111";   -- shows 0
      when "01" =>
        floor_led <= "0010";
        floor_seg <= "0000110";   -- shows 1
      when "10" =>
        floor_led <= "0100";
        floor_seg <= "1011011";   -- shows 2
      when "11" =>
        floor_led <= "1000";
        floor_seg <= "1001111";   -- shows 3
      when others =>              -- cannot happen, but keeps the case complete
        floor_led <= "0000";
        floor_seg <= "0000000";
    end case;
  end process;

end architecture rtl;
