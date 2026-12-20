library ieee;
use ieee.std_logic_1164.all;

entity request_reg is
    port (
        clk          : in  std_logic;
        rst          : in  std_logic;
        hall_up      : in  std_logic_vector(3 downto 0);
        hall_down    : in  std_logic_vector(3 downto 0);
        cab_req      : in  std_logic_vector(3 downto 0);
        clear_up     : in  std_logic_vector(3 downto 0);
        clear_down   : in  std_logic_vector(3 downto 0);
        clear_cab    : in  std_logic_vector(3 downto 0);
        pending_up   : out std_logic_vector(3 downto 0);
        pending_down : out std_logic_vector(3 downto 0);
        pending_cab  : out std_logic_vector(3 downto 0)
    );
end entity request_reg;

architecture rtl of request_reg is
    signal reg_up   : std_logic_vector(3 downto 0) := (others => '0');
    signal reg_down : std_logic_vector(3 downto 0) := (others => '0');
    signal reg_cab  : std_logic_vector(3 downto 0) := (others => '0');
begin
    process (clk)
        variable i : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                reg_up   <= (others => '0');
                reg_down <= (others => '0');
                reg_cab  <= (others => '0');
            else
                for i in 0 to 3 loop
                    -- Latch valid hall_up calls (Floor 3 has no up button)
                    if (i < 3) and (hall_up(i) = '1') then
                        reg_up(i) <= '1';
                    elsif clear_up(i) = '1' then
                        reg_up(i) <= '0';
                    end if;

                    -- Latch valid hall_down calls (Floor 0 has no down button)
                    if (i > 0) and (hall_down(i) = '1') then
                        reg_down(i) <= '1';
                    elsif clear_down(i) = '1' then
                        reg_down(i) <= '0';
                    end if;

                    -- Latch cabin destination requests
                    if cab_req(i) = '1' then
                        reg_cab(i) <= '1';
                    elsif clear_cab(i) = '1' then
                        reg_cab(i) <= '0';
                    end if;
                end loop;
            end if;
        end if;
    end process;

    pending_up   <= reg_up;
    pending_down <= reg_down;
    pending_cab  <= reg_cab;
end architecture rtl;