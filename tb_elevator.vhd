library ieee;
use ieee.std_logic_1164.all;

entity tb_elevator is
end entity tb_elevator;

architecture sim of tb_elevator is
    component elevator_top is
        generic (
            DOOR_CYCLES : positive := 5;
            MOVE_CYCLES : positive := 3
        );
        port (
            clk          : in  std_logic;
            rst          : in  std_logic;
            hall_up      : in  std_logic_vector(3 downto 0);
            hall_down    : in  std_logic_vector(3 downto 0);
            cab_req      : in  std_logic_vector(3 downto 0);
            floor_num    : out std_logic_vector(1 downto 0);
            floor_led    : out std_logic_vector(3 downto 0);
            floor_seg    : out std_logic_vector(6 downto 0);
            door_open    : out std_logic;
            moving_up    : out std_logic;
            moving_down  : out std_logic;
            dir_state    : out std_logic_vector(1 downto 0);
            dir_led_up   : out std_logic;
            dir_led_down : out std_logic;
            dir_idle     : out std_logic;
            pending_up   : out std_logic_vector(3 downto 0);
            pending_down : out std_logic_vector(3 downto 0);
            pending_cab  : out std_logic_vector(3 downto 0)
        );
    end component;

    signal clk          : std_logic := '0';
    signal rst          : std_logic := '1';
    signal hall_up      : std_logic_vector(3 downto 0) := (others => '0');
    signal hall_down    : std_logic_vector(3 downto 0) := (others => '0');
    signal cab_req      : std_logic_vector(3 downto 0) := (others => '0');
    signal floor_num    : std_logic_vector(1 downto 0);
    signal floor_led    : std_logic_vector(3 downto 0);
    signal floor_seg    : std_logic_vector(6 downto 0);
    signal door_open    : std_logic;
    signal moving_up    : std_logic;
    signal moving_down  : std_logic;
    signal dir_state    : std_logic_vector(1 downto 0);
    signal dir_led_up   : std_logic;
    signal dir_led_down : std_logic;
    signal dir_idle     : std_logic;
    signal pending_up   : std_logic_vector(3 downto 0);
    signal pending_down : std_logic_vector(3 downto 0);
    signal pending_cab  : std_logic_vector(3 downto 0);

    constant CLK_PERIOD : time := 10 ns;
    signal sim_done     : boolean := false;
begin
    dut : elevator_top
        generic map (
            DOOR_CYCLES => 5,
            MOVE_CYCLES => 3
        )
        port map (
            clk          => clk,
            rst          => rst,
            hall_up      => hall_up,
            hall_down    => hall_down,
            cab_req      => cab_req,
            floor_num    => floor_num,
            floor_led    => floor_led,
            floor_seg    => floor_seg,
            door_open    => door_open,
            moving_up    => moving_up,
            moving_down  => moving_down,
            dir_state    => dir_state,
            dir_led_up   => dir_led_up,
            dir_led_down => dir_led_down,
            dir_idle     => dir_idle,
            pending_up   => pending_up,
            pending_down => pending_down,
            pending_cab  => pending_cab
        );

    clk_proc : process
    begin
        while not sim_done loop
            clk <= '0';
            wait for CLK_PERIOD / 2;
            clk <= '1';
            wait for CLK_PERIOD / 2;
        end loop;
        wait;
    end process;

    safety_monitor : process (clk)
    begin
        if rising_edge(clk) and (rst = '0') then
            assert not ((moving_up = '1') and (moving_down = '1'))
                report "SAFETY ERROR: moving_up and moving_down asserted simultaneously"
                severity failure;

            if door_open = '1' then
                assert (moving_up = '0') and (moving_down = '0')
                    report "SAFETY ERROR: cabin moved while doors were open"
                    severity failure;
            end if;
        end if;
    end process;

    stim_proc : process
        variable saw_floor2_door_up   : boolean := false;
        variable saw_floor3_door_up   : boolean := false;
        variable saw_floor2_door_down : boolean := false;
        variable cycle_count          : integer := 0;
    begin
        -- Reset for 2 cycles
        rst <= '1';
        wait for 2 * CLK_PERIOD;
        rst <= '0';
        wait for CLK_PERIOD;

        -- Request Floor 3 from inside the cabin
        cab_req(3) <= '1';
        wait for CLK_PERIOD;
        cab_req(3) <= '0';

        -- Wait until cabin leaves Floor 0, then latch Floor 2 hall_down once
        wait until floor_num = "01";
        hall_down(2) <= '1';
        wait for CLK_PERIOD;
        hall_down(2) <= '0';

        -- Monitor SCAN behavior up to Floor 3 and back down to Floor 2
        while (not saw_floor2_door_down) and (cycle_count < 120) loop
            wait for CLK_PERIOD;
            cycle_count := cycle_count + 1;

            if (floor_num = "10") and (dir_state = "01") and (door_open = '1') then
                saw_floor2_door_up := true;
            end if;

            if (floor_num = "11") and (door_open = '1') then
                saw_floor3_door_up := true;
            end if;

            if saw_floor3_door_up and (floor_num = "10") and (dir_state = "10") and (door_open = '1') then
                saw_floor2_door_down := true;
            end if;
        end loop;

        assert not saw_floor2_door_up
            report "SCAN ERROR: elevator wrongly stopped at Floor 2 while going UP"
            severity error;

        assert saw_floor3_door_up
            report "SCAN ERROR: elevator did not open doors at Floor 3"
            severity error;

        assert saw_floor2_door_down
            report "SCAN ERROR: elevator did not return to serve Floor 2 while going DOWN"
            severity error;

        assert pending_down(2) = '0'
            report "SCAN ERROR: pending_down(2) was not cleared after serving Floor 2 going DOWN"
            severity error;

        report "SCAN directional test passed successfully" severity note;

        sim_done <= true;
        wait;
    end process;
end architecture sim;