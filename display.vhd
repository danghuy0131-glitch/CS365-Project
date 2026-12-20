library ieee;
use ieee.std_logic_1164.all;

entity display is
    port (
        floor_num    : in  std_logic_vector(1 downto 0);
        door_open    : in  std_logic;
        moving_up    : in  std_logic;
        moving_down  : in  std_logic;
        dir_state    : in  std_logic_vector(1 downto 0);
        floor_led    : out std_logic_vector(3 downto 0);
        floor_seg    : out std_logic_vector(6 downto 0);
        dir_led_up   : out std_logic;
        dir_led_down : out std_logic;
        dir_idle     : out std_logic
    );
end entity display;

architecture rtl of display is
begin
    process (floor_num)
 begin
    case floor_num is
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

    dir_led_up   <= '1' when dir_state = "01" else '0';
    dir_led_down <= '1' when dir_state = "10" else '0';
    dir_idle     <= '1' when (dir_state = "00") and (door_open = '0') and (moving_up = '0') and (moving_down = '0') else '0';
end architecture rtl;