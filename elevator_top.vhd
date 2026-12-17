-- ============================================================
-- elevator_top.vhd
-- Top-level: only connects the sub-modules together (no logic here).
--
--  buttons --> request_reg --pending--> controller --> display
--                   ^--clear_req---------|   |  ^
--                                  door_timer  move_timer
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;

entity elevator_top is
  generic (
    DOOR_CYCLES : positive := 5;   -- clock cycles the door stays open (small for simulation)
    MOVE_CYCLES : positive := 3    -- clock cycles to travel one floor (small for simulation)
  );
  port (
    clk         : in  std_logic;
    rst         : in  std_logic;                      -- synchronous, active high
    hall_up     : in  std_logic_vector(3 downto 0);   -- up call buttons (bit i = floor i)
    hall_down   : in  std_logic_vector(3 downto 0);   -- down call buttons (bit i = floor i)
    cab_req     : in  std_logic_vector(3 downto 0);   -- cabin floor buttons (bit i = floor i)
    floor_num   : out std_logic_vector(1 downto 0);   -- current floor 0..3
    floor_led   : out std_logic_vector(3 downto 0);   -- one LED per floor
    floor_seg   : out std_logic_vector(6 downto 0);   -- 7-segment pattern (g f e d c b a)
    door_open   : out std_logic;
    moving_up   : out std_logic;
    moving_down : out std_logic
  );
end entity elevator_top;

architecture structural of elevator_top is

  -- Wires between the modules
  signal pending_s       : std_logic_vector(3 downto 0);  -- remembered requests
  signal current_floor_s : std_logic_vector(1 downto 0);  -- floor from controller
  signal clear_req_s     : std_logic;                     -- "serve this floor" pulse
  signal door_timer_en_s : std_logic;
  signal door_done_s     : std_logic;
  signal move_timer_en_s : std_logic;
  signal move_done_s     : std_logic;

begin

  u_request_reg : entity work.request_reg
    port map (
      clk           => clk,
      rst           => rst,
      hall_up       => hall_up,
      hall_down     => hall_down,
      cab_req       => cab_req,
      clear_req     => clear_req_s,
      current_floor => current_floor_s,
      pending       => pending_s
    );

  u_controller : entity work.controller
    port map (
      clk           => clk,
      rst           => rst,
      pending       => pending_s,
      door_done     => door_done_s,
      move_done     => move_done_s,
      current_floor => current_floor_s,
      door_open     => door_open,
      moving_up     => moving_up,
      moving_down   => moving_down,
      clear_req     => clear_req_s,
      door_timer_en => door_timer_en_s,
      move_timer_en => move_timer_en_s
    );

  -- Timer 1: how long the door stays open
  u_door_timer : entity work.door_timer
    generic map (HOLD_CYCLES => DOOR_CYCLES)
    port map (
      clk    => clk,
      rst    => rst,
      enable => door_timer_en_s,
      done   => door_done_s
    );

  -- Timer 2: same entity, reused to time the travel between two floors
  u_move_timer : entity work.door_timer
    generic map (HOLD_CYCLES => MOVE_CYCLES)
    port map (
      clk    => clk,
      rst    => rst,
      enable => move_timer_en_s,
      done   => move_done_s
    );

  u_display : entity work.display
    port map (
      current_floor => current_floor_s,
      floor_led     => floor_led,
      floor_seg     => floor_seg
    );

  floor_num <= current_floor_s;

end architecture structural;
