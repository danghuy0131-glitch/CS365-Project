library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity controller is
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
        dir_state    : out std_logic_vector(1 downto 0) -- 00: IDLE, 01: UP, 10: DOWN
    );
end entity controller;

architecture rtl of controller is
    type state_t is (S_IDLE, S_MOVE_UP, S_MOVE_DOWN, S_DOOR_OPEN);
    type dir_t   is (DIR_IDLE, DIR_UP, DIR_DOWN);

    component door_timer is
        generic (
            HOLD_CYCLES : positive := 5
        );
        port (
            clk    : in  std_logic;
            rst    : in  std_logic;
            enable : in  std_logic;
            done   : out std_logic
        );
    end component;

    signal state         : state_t := S_IDLE;
    signal dir           : dir_t   := DIR_IDLE;
    signal floor_reg     : integer range 0 to 3 := 0;

    signal door_timer_en : std_logic := '0';
    signal door_done     : std_logic := '0';
    signal move_timer_en : std_logic := '0';
    signal move_done     : std_logic := '0';

    signal clr_up_reg    : std_logic_vector(3 downto 0) := (others => '0');
    signal clr_down_reg  : std_logic_vector(3 downto 0) := (others => '0');
    signal clr_cab_reg   : std_logic_vector(3 downto 0) := (others => '0');

    function has_req_above(
        f    : integer;
        p_u  : std_logic_vector(3 downto 0);
        p_d  : std_logic_vector(3 downto 0);
        p_c  : std_logic_vector(3 downto 0)
    ) return boolean is
        variable i : integer;
    begin
        if f >= 3 then
            return false;
        end if;
        for i in 0 to 3 loop
            if i > f then
                if (p_u(i) = '1') or (p_d(i) = '1') or (p_c(i) = '1') then
                    return true;
                end if;
            end if;
        end loop;
        return false;
    end function;

    function has_req_below(
        f    : integer;
        p_u  : std_logic_vector(3 downto 0);
        p_d  : std_logic_vector(3 downto 0);
        p_c  : std_logic_vector(3 downto 0)
    ) return boolean is
        variable i : integer;
    begin
        if f <= 0 then
            return false;
        end if;
        for i in 0 to 3 loop
            if i < f then
                if (p_u(i) = '1') or (p_d(i) = '1') or (p_c(i) = '1') then
                    return true;
                end if;
            end if;
        end loop;
        return false;
    end function;
begin
    u_door_timer : door_timer
        generic map (
            HOLD_CYCLES => DOOR_CYCLES
        )
        port map (
            clk    => clk,
            rst    => rst,
            enable => door_timer_en,
            done   => door_done
        );

    u_move_timer : door_timer
        generic map (
            HOLD_CYCLES => MOVE_CYCLES
        )
        port map (
            clk    => clk,
            rst    => rst,
            enable => move_timer_en,
            done   => move_done
        );

    process (clk)
        variable above_any : boolean;
        variable below_any : boolean;
        variable stop_here : boolean;
    begin
        if rising_edge(clk) then
            clr_up_reg   <= (others => '0');
            clr_down_reg <= (others => '0');
            clr_cab_reg  <= (others => '0');

            if rst = '1' then
                state         <= S_IDLE;
                dir           <= DIR_IDLE;
                floor_reg     <= 0;
                door_timer_en <= '0';
                move_timer_en <= '0';
            else
                above_any := has_req_above(floor_reg, pending_up, pending_down, pending_cab);
                below_any := has_req_below(floor_reg, pending_up, pending_down, pending_cab);

                case state is
                    when S_IDLE =>
                        door_timer_en <= '0';
                        move_timer_en <= '0';

                        case dir is
                            when DIR_UP =>
                                stop_here := (pending_cab(floor_reg) = '1') or
                                             (pending_up(floor_reg) = '1') or
                                             ((not above_any) and (pending_down(floor_reg) = '1'));
                                if stop_here then
                                    if pending_cab(floor_reg) = '1' then
                                        clr_cab_reg(floor_reg) <= '1';
                                    end if;
                                    if pending_up(floor_reg) = '1' then
                                        clr_up_reg(floor_reg) <= '1';
                                    end if;
                                    if (not above_any) and (pending_down(floor_reg) = '1') then
                                        clr_down_reg(floor_reg) <= '1';
                                    end if;
                                    door_timer_en <= '1';
                                    state         <= S_DOOR_OPEN;
                                elsif above_any then
                                    move_timer_en <= '1';
                                    state         <= S_MOVE_UP;
                                elsif below_any then
                                    dir           <= DIR_DOWN;
                                    move_timer_en <= '1';
                                    state         <= S_MOVE_DOWN;
                                else
                                    dir <= DIR_IDLE;
                                end if;

                            when DIR_DOWN =>
                                stop_here := (pending_cab(floor_reg) = '1') or
                                             (pending_down(floor_reg) = '1') or
                                             ((not below_any) and (pending_up(floor_reg) = '1'));
                                if stop_here then
                                    if pending_cab(floor_reg) = '1' then
                                        clr_cab_reg(floor_reg) <= '1';
                                    end if;
                                    if pending_down(floor_reg) = '1' then
                                        clr_down_reg(floor_reg) <= '1';
                                    end if;
                                    if (not below_any) and (pending_up(floor_reg) = '1') then
                                        clr_up_reg(floor_reg) <= '1';
                                    end if;
                                    door_timer_en <= '1';
                                    state         <= S_DOOR_OPEN;
                                elsif below_any then
                                    move_timer_en <= '1';
                                    state         <= S_MOVE_DOWN;
                                elsif above_any then
                                    dir           <= DIR_UP;
                                    move_timer_en <= '1';
                                    state         <= S_MOVE_UP;
                                else
                                    dir <= DIR_IDLE;
                                end if;

                            when DIR_IDLE =>
                                if (pending_cab(floor_reg) = '1') or
                                   (pending_up(floor_reg) = '1') or
                                   (pending_down(floor_reg) = '1') then
                                    if pending_cab(floor_reg) = '1' then
                                        clr_cab_reg(floor_reg) <= '1';
                                    end if;
                                    if pending_up(floor_reg) = '1' then
                                        clr_up_reg(floor_reg) <= '1';
                                    end if;
                                    if pending_down(floor_reg) = '1' then
                                        clr_down_reg(floor_reg) <= '1';
                                    end if;
                                    door_timer_en <= '1';
                                    state         <= S_DOOR_OPEN;
                                elsif above_any then
                                    dir           <= DIR_UP;
                                    move_timer_en <= '1';
                                    state         <= S_MOVE_UP;
                                elsif below_any then
                                    dir           <= DIR_DOWN;
                                    move_timer_en <= '1';
                                    state         <= S_MOVE_DOWN;
                                end if;
                        end case;

                    when S_MOVE_UP =>
                        door_timer_en <= '0';
                        if move_done = '1' then
                            move_timer_en <= '0';
                            if floor_reg < 3 then
                                floor_reg <= floor_reg + 1;
                            end if;
                            state <= S_IDLE;
                        else
                            move_timer_en <= '1';
                        end if;

                    when S_MOVE_DOWN =>
                        door_timer_en <= '0';
                        if move_done = '1' then
                            move_timer_en <= '0';
                            if floor_reg > 0 then
                                floor_reg <= floor_reg - 1;
                            end if;
                            state <= S_IDLE;
                        else
                            move_timer_en <= '1';
                        end if;

                    when S_DOOR_OPEN =>
                        move_timer_en <= '0';
                        if door_done = '1' then
                            door_timer_en <= '0';
                            -- Update direction after serving current floor
                            above_any := has_req_above(floor_reg, pending_up, pending_down, pending_cab);
                            below_any := has_req_below(floor_reg, pending_up, pending_down, pending_cab);
                            if dir = DIR_UP then
                                if not above_any then
                                    if below_any then
                                        dir <= DIR_DOWN;
                                    else
                                        dir <= DIR_IDLE;
                                    end if;
                                end if;
                            elsif dir = DIR_DOWN then
                                if not below_any then
                                    if above_any then
                                        dir <= DIR_UP;
                                    else
                                        dir <= DIR_IDLE;
                                    end if;
                                end if;
                            else
                                if above_any then
                                    dir <= DIR_UP;
                                elsif below_any then
                                    dir <= DIR_DOWN;
                                else
                                    dir <= DIR_IDLE;
                                end if;
                            end if;
                            state <= S_IDLE;
                        else
                            door_timer_en <= '1';
                        end if;
                end case;
            end if;
        end if;
    end process;

    floor_num   <= std_logic_vector(to_unsigned(floor_reg, 2));
    door_open   <= '1' when state = S_DOOR_OPEN else '0';
    moving_up   <= '1' when state = S_MOVE_UP   else '0';
    moving_down <= '1' when state = S_MOVE_DOWN else '0';

    clear_up    <= clr_up_reg;
    clear_down  <= clr_down_reg;
    clear_cab   <= clr_cab_reg;

    dir_state <= "01" when dir = DIR_UP   else
                 "10" when dir = DIR_DOWN else
                 "00";
end architecture rtl;