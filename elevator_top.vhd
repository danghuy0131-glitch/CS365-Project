library ieee;
use ieee.std_logic_1164.all;

entity elevator_top is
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
end entity elevator_top;

architecture structural of elevator_top is
    component request_reg is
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
    end component;

    component controller is
        generic (
            DOOR_CYCLES : positive := 5;
            MOVE_CYCLES : positive := 3
        );
        port (
            clk          : in  std_logic;
            rst          : in  std_logic;
            pending_up   : in  std_logic_vector(3 downto 0);
            pending_down : in  std_logic_vector(3 downto 0);
            pending_cab  : in  std_logic_vector(3 downto 0);
            clear_up     : out std_logic_vector(3 downto 0);
            clear_down   : out std_logic_vector(3 downto 0);
            clear_cab    : out std_logic_vector(3 downto 0);
            floor_num    : out std_logic_vector(1 downto 0);
            door_open    : out std_logic;
            moving_up    : out std_logic;
            moving_down  : out std_logic;
            dir_state    : out std_logic_vector(1 downto 0)
        );
    end component;

    component display is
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
    end component;

    signal pend_up_s    : std_logic_vector(3 downto 0);
    signal pend_down_s  : std_logic_vector(3 downto 0);
    signal pend_cab_s   : std_logic_vector(3 downto 0);
    signal clear_up_s   : std_logic_vector(3 downto 0);
    signal clear_down_s : std_logic_vector(3 downto 0);
    signal clear_cab_s  : std_logic_vector(3 downto 0);
    signal floor_s      : std_logic_vector(1 downto 0);
    signal door_s       : std_logic;
    signal up_s         : std_logic;
    signal down_s       : std_logic;
    signal dir_s        : std_logic_vector(1 downto 0);
begin
    u_req_reg : request_reg
        port map (
            clk          => clk,
            rst          => rst,
            hall_up      => hall_up,
            hall_down    => hall_down,
            cab_req      => cab_req,
            clear_up     => clear_up_s,
            clear_down   => clear_down_s,
            clear_cab    => clear_cab_s,
            pending_up   => pend_up_s,
            pending_down => pend_down_s,
            pending_cab  => pend_cab_s
        );

    u_ctrl : controller
        generic map (
            DOOR_CYCLES => DOOR_CYCLES,
            MOVE_CYCLES => MOVE_CYCLES
        )
        port map (
            clk          => clk,
            rst          => rst,
            pending_up   => pend_up_s,
            pending_down => pend_down_s,
            pending_cab  => pend_cab_s,
            clear_up     => clear_up_s,
            clear_down   => clear_down_s,
            clear_cab    => clear_cab_s,
            floor_num    => floor_s,
            door_open    => door_s,
            moving_up    => up_s,
            moving_down  => down_s,
            dir_state    => dir_s
        );

    u_disp : display
        port map (
            floor_num    => floor_s,
            door_open    => door_s,
            moving_up    => up_s,
            moving_down  => down_s,
            dir_state    => dir_s,
            floor_led    => floor_led,
            floor_seg    => floor_seg,
            dir_led_up   => dir_led_up,
            dir_led_down => dir_led_down,
            dir_idle     => dir_idle
        );

    floor_num    <= floor_s;
    door_open    <= door_s;
    moving_up    <= up_s;
    moving_down  <= down_s;
    dir_state    <= dir_s;
    pending_up   <= pend_up_s;
    pending_down <= pend_down_s;
    pending_cab  <= pend_cab_s;
end architecture structural;