-- ============================================================
-- request_reg.vhd
-- Remembers (latches) floor requests until they are served.
-- One bit per floor: pending(i) = '1' means "someone wants floor i".
-- Bit i of every button vector belongs to floor i.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity request_reg is
  port (
    clk           : in  std_logic;
    rst           : in  std_logic;                      -- synchronous, active high
    hall_up       : in  std_logic_vector(3 downto 0);   -- "up" call button at each floor
    hall_down     : in  std_logic_vector(3 downto 0);   -- "down" call button at each floor
    cab_req       : in  std_logic_vector(3 downto 0);   -- floor buttons inside the cabin
    clear_req     : in  std_logic;                      -- '1' = clear the request of the current floor
    current_floor : in  std_logic_vector(1 downto 0);   -- floor the cabin is at (0 to 3)
    pending       : out std_logic_vector(3 downto 0)    -- remembered requests
  );
end entity request_reg;

architecture rtl of request_reg is
  -- Internal copy of the stored requests (an 'out' port cannot be read back)
  signal pending_reg : std_logic_vector(3 downto 0) := (others => '0');
begin

  process (clk)
    variable new_req : std_logic_vector(3 downto 0);  -- buttons pressed right now
    variable next_p  : std_logic_vector(3 downto 0);  -- what we will store
  begin
    if rising_edge(clk) then
      if rst = '1' then
        pending_reg <= (others => '0');                -- reset forgets everything
      else
        -- Floor 3 has no "up" button and floor 0 has no "down" button,
        -- so those two bits are masked out (ignored).
        new_req := (hall_up and "0111") or (hall_down and "1110") or cab_req;

        -- Remember old requests plus any new button press
        next_p := pending_reg or new_req;

        -- When the door is open at a floor, that floor's request is served
        if clear_req = '1' then
          next_p(to_integer(unsigned(current_floor))) := '0';
        end if;

        pending_reg <= next_p;
      end if;
    end if;
  end process;

  pending <= pending_reg;

end architecture rtl;
