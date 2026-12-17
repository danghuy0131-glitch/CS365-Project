-- ============================================================
-- controller.vhd
-- Finite State Machine (FSM) of the elevator.
--
--   S_IDLE      : the "decision" state. Looks at pending requests and decides
--                 what to do next (open door / go up / go down / stay).
--   S_MOVE_UP   : cabin travelling up one floor   (move timer running)
--   S_MOVE_DOWN : cabin travelling down one floor (move timer running)
--   S_DOOR_OPEN : door open, request of this floor is cleared (door timer running)
--
-- Every other state returns to S_IDLE, so ALL decisions are made in one place.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity controller is
  port (
    clk           : in  std_logic;
    rst           : in  std_logic;                     -- synchronous, active high
    pending       : in  std_logic_vector(3 downto 0);  -- remembered requests (from request_reg)
    door_done     : in  std_logic;                     -- door timer finished
    move_done     : in  std_logic;                     -- travel timer finished (one floor passed)
    current_floor : out std_logic_vector(1 downto 0);  -- floor number 0..3
    door_open     : out std_logic;                     -- '1' while door is open
    moving_up     : out std_logic;                     -- '1' while cabin moves up
    moving_down   : out std_logic;                     -- '1' while cabin moves down
    clear_req     : out std_logic;                     -- tells request_reg to clear this floor
    door_timer_en : out std_logic;                     -- enables the door timer
    move_timer_en : out std_logic                      -- enables the travel timer
  );
end entity controller;

architecture rtl of controller is

  type state_type is (S_IDLE, S_MOVE_UP, S_MOVE_DOWN, S_DOOR_OPEN);

  signal state      : state_type := S_IDLE;   -- present state
  signal next_state : state_type := S_IDLE;   -- state to move to at the next clock edge
  signal floor_reg  : integer range 0 to 3 := 0;   -- current floor
  signal going_up   : boolean := true;             -- last direction of travel (remembered)

  -- Simple yes/no facts about the pending requests, relative to the current floor
  signal req_here   : boolean;   -- request at the floor we are on
  signal req_above  : boolean;   -- at least one request on a higher floor
  signal req_below  : boolean;   -- at least one request on a lower floor

  -- Is any request on a floor higher than f?
  function has_above(p : std_logic_vector(3 downto 0); f : integer) return boolean is
  begin
    for i in 0 to 3 loop
      if i > f and p(i) = '1' then
        return true;
      end if;
    end loop;
    return false;
  end function has_above;

  -- Is any request on a floor lower than f?
  function has_below(p : std_logic_vector(3 downto 0); f : integer) return boolean is
  begin
    for i in 0 to 3 loop
      if i < f and p(i) = '1' then
        return true;
      end if;
    end loop;
    return false;
  end function has_below;

begin

  -- --------------------------------------------------------
  -- Request facts (concurrent, always up to date)
  -- --------------------------------------------------------
  req_here  <= (pending(floor_reg) = '1');
  req_above <= has_above(pending, floor_reg);
  req_below <= has_below(pending, floor_reg);

  -- --------------------------------------------------------
  -- Process 1: registers (state, floor, direction) - updated on the clock edge
  -- --------------------------------------------------------
  seq_proc : process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state     <= S_IDLE;
        floor_reg <= 0;          -- start at floor 0
        going_up  <= true;
      else
        state <= next_state;

        -- The floor number changes ONLY in the two moving states, when the
        -- travel timer finishes. So it can never change while the door is open.
        -- (S_MOVE_UP is only entered when a request is above, so floor_reg+1
        --  never exceeds 3; same idea for S_MOVE_DOWN and floor 0.)
        if state = S_MOVE_UP and move_done = '1' then
          floor_reg <= floor_reg + 1;
        elsif state = S_MOVE_DOWN and move_done = '1' then
          floor_reg <= floor_reg - 1;
        end if;

        -- Remember the direction we start moving in
        if state = S_IDLE then
          if next_state = S_MOVE_UP then
            going_up <= true;
          elsif next_state = S_MOVE_DOWN then
            going_up <= false;
          end if;
        end if;
      end if;
    end if;
  end process seq_proc;

  -- --------------------------------------------------------
  -- Process 2: next-state logic (purely combinational)
  -- --------------------------------------------------------
  next_state_proc : process (state, req_here, req_above, req_below,
                             going_up, door_done, move_done)
  begin
    next_state <= state;                      -- default: stay in the same state

    case state is

      when S_IDLE =>
        if req_here then                      -- 1) someone wants THIS floor: open the door
          next_state <= S_DOOR_OPEN;
        elsif going_up and req_above then     -- 2) keep going up while requests remain above
          next_state <= S_MOVE_UP;
        elsif (not going_up) and req_below then   -- 3) keep going down while requests remain below
          next_state <= S_MOVE_DOWN;
        elsif req_above then                  -- 4) nothing ahead: reverse and go up
          next_state <= S_MOVE_UP;
        elsif req_below then                  -- 5) nothing ahead: reverse and go down
          next_state <= S_MOVE_DOWN;
        end if;                               -- 6) no requests: stay idle

      when S_MOVE_UP | S_MOVE_DOWN =>
        if move_done = '1' then               -- one floor travelled: go back and decide again
          next_state <= S_IDLE;
        end if;

      when S_DOOR_OPEN =>
        if door_done = '1' then               -- door time over: close door and decide again
          next_state <= S_IDLE;
        end if;

    end case;
  end process next_state_proc;

  -- --------------------------------------------------------
  -- Outputs (decoded from the single state register, so door_open
  -- and moving_* can never be '1' at the same time)
  -- --------------------------------------------------------
  current_floor <= std_logic_vector(to_unsigned(floor_reg, 2));

  door_open     <= '1' when state = S_DOOR_OPEN else '0';
  moving_up     <= '1' when state = S_MOVE_UP   else '0';
  moving_down   <= '1' when state = S_MOVE_DOWN else '0';

  clear_req     <= '1' when state = S_DOOR_OPEN else '0';
  door_timer_en <= '1' when state = S_DOOR_OPEN else '0';
  move_timer_en <= '1' when (state = S_MOVE_UP or state = S_MOVE_DOWN) else '0';

end architecture rtl;
