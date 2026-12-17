-- ============================================================
-- tb_elevator.vhd
-- Self-checking testbench. Every test prints PASS or stops with FAIL.
-- Tests: reset, single call, simultaneous calls + direction reversal,
--        call during travel, top/bottom floor edges, unused buttons,
--        door-open safety lock, reset during travel.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_elevator is
end entity tb_elevator;

architecture sim of tb_elevator is

  constant CLK_PERIOD  : time     := 10 ns;
  constant DOOR_CYCLES : positive := 5;   -- door time in clock cycles (same as DUT generic)
  constant MOVE_CYCLES : positive := 3;   -- travel time per floor (same as DUT generic)
  constant NONE        : std_logic_vector(3 downto 0) := "0000";  -- "no buttons pressed"

  -- Signals connected to the design under test (DUT)
  signal clk         : std_logic := '0';
  signal rst         : std_logic := '1';
  signal hall_up     : std_logic_vector(3 downto 0) := (others => '0');
  signal hall_down   : std_logic_vector(3 downto 0) := (others => '0');
  signal cab_req     : std_logic_vector(3 downto 0) := (others => '0');
  signal floor_num   : std_logic_vector(1 downto 0);
  signal floor_led   : std_logic_vector(3 downto 0);
  signal floor_seg   : std_logic_vector(6 downto 0);
  signal door_open   : std_logic;
  signal moving_up   : std_logic;
  signal moving_down : std_logic;

  signal sim_done    : boolean := false;                    -- stops the clock
  signal last_floor  : std_logic_vector(1 downto 0) := "00"; -- floor one clock ago (for safety check)

begin

  -- Design under test
  dut : entity work.elevator_top
    generic map (DOOR_CYCLES => DOOR_CYCLES, MOVE_CYCLES => MOVE_CYCLES)
    port map (
      clk => clk, rst => rst,
      hall_up => hall_up, hall_down => hall_down, cab_req => cab_req,
      floor_num => floor_num, floor_led => floor_led, floor_seg => floor_seg,
      door_open => door_open, moving_up => moving_up, moving_down => moving_down
    );

  -- Clock generator (stops when the test is finished)
  clk <= not clk after CLK_PERIOD / 2 when not sim_done else clk;

  -- --------------------------------------------------------
  -- Safety monitor: runs all the time.
  -- While the door is open the floor must not change and the cabin must not move.
  -- --------------------------------------------------------
  safety_monitor : process (clk)
  begin
    if rising_edge(clk) then
      if door_open = '1' then
        assert floor_num = last_floor
          report "FAIL: floor changed while door was open" severity failure;
        assert moving_up = '0' and moving_down = '0'
          report "FAIL: cabin moving while door was open" severity failure;
      end if;
      last_floor <= floor_num;
    end if;
  end process safety_monitor;

  -- --------------------------------------------------------
  -- Stimulus and checks
  -- --------------------------------------------------------
  stimulus : process

    -- Wait n clock cycles
    procedure wait_cycles(n : in integer) is
    begin
      for i in 1 to n loop
        wait until rising_edge(clk);
      end loop;
    end procedure;

    -- Press buttons for exactly one clock cycle (like a quick tap)
    procedure press(hu, hd, cab : in std_logic_vector(3 downto 0)) is
    begin
      hall_up <= hu;  hall_down <= hd;  cab_req <= cab;
      wait until rising_edge(clk);
      hall_up <= NONE;  hall_down <= NONE;  cab_req <= NONE;
    end procedure;

    -- Wait until the door opens, then check it opened at floor f
    procedure wait_door_open(f : in integer) is
    begin
      for i in 1 to 200 loop
        wait until rising_edge(clk);
        exit when door_open = '1';
      end loop;
      assert door_open = '1'
        report "FAIL: timeout - door never opened (expected floor "
               & integer'image(f) & ")" severity failure;
      assert to_integer(unsigned(floor_num)) = f
        report "FAIL: door opened at floor "
               & integer'image(to_integer(unsigned(floor_num)))
               & ", expected " & integer'image(f) severity failure;
      report "PASS: door opened at floor " & integer'image(f);
    end procedure;

    -- Wait until the door has closed again
    procedure wait_door_closed is
    begin
      while door_open = '1' loop
        wait until rising_edge(clk);
      end loop;
    end procedure;

    -- Wait for the door to open at floor f and then close
    procedure expect_door(f : in integer) is
    begin
      wait_door_open(f);
      wait_door_closed;
    end procedure;

  begin

    -- ---------- Test 0: reset ----------
    report "Test 0: reset";
    rst <= '1';
    wait_cycles(3);
    rst <= '0';
    wait_cycles(1);
    assert floor_num = "00" and door_open = '0' and moving_up = '0' and moving_down = '0'
      report "FAIL: not idle at floor 0 after reset" severity failure;
    assert floor_led = "0001" and floor_seg = "0111111"
      report "FAIL: display wrong for floor 0" severity failure;
    report "PASS: reset -> floor 0, door closed, not moving";

    -- ---------- Test 1: single call ----------
    report "Test 1: hall-up call at floor 2";
    press("0100", NONE, NONE);
    expect_door(2);
    assert floor_led = "0100" and floor_seg = "1011011"
      report "FAIL: display wrong for floor 2" severity failure;

    -- ---------- Test 2: simultaneous calls, direction reversal ----------
    -- Cabin is at floor 2, last moved up: it must serve floor 3 first, then reverse to floor 0.
    report "Test 2: floor 3 (cabin) and floor 0 (hall-up) pressed together";
    press("0001", NONE, "1000");
    expect_door(3);
    expect_door(0);

    -- ---------- Test 3: call made while travelling ----------
    -- Heading 0 -> 3, floor 1 is pressed one clock later: must stop at 1 first.
    report "Test 3: floor 1 pressed while going to floor 3";
    press(NONE, NONE, "1000");
    press(NONE, NONE, "0010");
    expect_door(1);
    expect_door(3);

    -- ---------- Test 4: top floor edge ----------
    report "Test 4: press floor 3 while already at floor 3 (top)";
    press(NONE, NONE, "1000");
    expect_door(3);

    -- ---------- Test 5: bottom floor edge ----------
    report "Test 5: go to floor 0, then press floor 0 again (bottom)";
    press(NONE, NONE, "0001");
    expect_door(0);
    press(NONE, NONE, "0001");
    expect_door(0);

    -- ---------- Test 6: buttons that do not exist are ignored ----------
    -- hall_up at floor 3 and hall_down at floor 0 are not real buttons.
    report "Test 6: nonexistent buttons (hall_up(3), hall_down(0)) are ignored";
    press("1000", "0001", NONE);
    wait_cycles(20);
    assert door_open = '0' and moving_up = '0' and moving_down = '0' and floor_num = "00"
      report "FAIL: cabin reacted to a nonexistent button" severity failure;
    report "PASS: nonexistent buttons ignored";

    -- ---------- Test 7: door-open safety lock ----------
    report "Test 7: buttons pressed while the door is open";
    press(NONE, NONE, "0100");              -- go to floor 2
    wait_door_open(2);
    press(NONE, NONE, "0001");              -- press floor 0 while door is open at floor 2
    while door_open = '1' loop              -- the floor must stay 2 the whole time
      assert floor_num = "10"
        report "FAIL: floor changed while door open" severity failure;
      wait until rising_edge(clk);
    end loop;
    report "PASS: floor stayed 2 while door was open";
    wait_door_open(0);                      -- the floor-0 request was remembered and served
    press(NONE, NONE, "0001");              -- press THIS floor while door is open
    wait_door_closed;
    wait_cycles(15);
    assert door_open = '0' and moving_up = '0' and moving_down = '0' and floor_num = "00"
      report "FAIL: request at open-door floor was not absorbed" severity failure;
    report "PASS: press at the open-door floor did not reopen the door";

    -- ---------- Test 8: reset during travel ----------
    report "Test 8: reset while the cabin is moving";
    press(NONE, NONE, "1000");
    wait_cycles(6);
    assert moving_up = '1' and floor_num /= "00"
      report "FAIL: test setup - cabin should be moving above floor 0" severity failure;
    rst <= '1';
    wait_cycles(2);
    rst <= '0';
    wait_cycles(1);
    assert floor_num = "00" and door_open = '0' and moving_up = '0' and moving_down = '0'
      report "FAIL: reset did not return to idle at floor 0" severity failure;
    wait_cycles(15);                        -- old request must be forgotten
    assert moving_up = '0' and door_open = '0' and floor_num = "00"
      report "FAIL: old request survived reset" severity failure;
    report "PASS: reset during travel -> floor 0, requests cleared";

    report "ALL TESTS PASSED";
    sim_done <= true;
    wait;
  end process stimulus;

end architecture sim;
