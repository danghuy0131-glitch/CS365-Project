#!/usr/bin/env python3
"""
elevator_hud.py
Heads-Up Display (HUD) for the 4-floor VHDL elevator controller (Floors 0..3).
Supports interactive cabin requests (cab_req) and hall call buttons (hall_up, hall_down)
with directional SCAN/LOOK state reporting.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import tkinter as tk
from dataclasses import dataclass, field

# =====================================================================
# 1. CONFIGURATION & THEME COLOURS
# =====================================================================
LOG_NAME = "sim_log.txt"
FRAME_MS = 20
CHUNK_CYCLES = 24

RTL_FILES = [
    "request_reg.vhd",
    "door_timer.vhd",
    "controller.vhd",
    "display.vhd",
    "elevator_top.vhd",
]

BG        = "#1e222b"
PANEL     = "#2a303c"
LINE      = "#5d6d7e"
TEXT      = "#ecf0f1"
DIM_TEXT  = "#aab7b8"
LAMP_OFF  = "#3a4150"
RED       = "#e74c3c"
GREEN     = "#2ecc71"
AMBER     = "#f5b041"
BLUE      = "#5dade2"
CABIN     = "#5d6d7e"
CABIN_IN  = "#f7dc6f"
DOOR      = "#aab7b8"

DIR_NAME_MAP = {
    "00": "IDLE",
    "01": "UP",
    "10": "DOWN",
    "11": "RES",
}


# =====================================================================
# 2. DATA MODEL & LOG PARSER
# =====================================================================
@dataclass
class Sample:
    """Signal snapshot for a single VHDL clock cycle."""
    step: int
    rst: int
    hall_up: str          # (3 downto 0): index 0 -> Floor 3, index 3 -> Floor 0
    hall_down: str        # (3 downto 0)
    cab_req: str          # (3 downto 0)
    floor_num: int        # 0..3
    floor_led: str        # (3 downto 0)
    floor_seg: str        # (6 downto 0): g f e d c b a
    door_open: int
    moving_up: int
    moving_down: int
    dir_state: str = "00" # 00: IDLE, 01: UP, 10: DOWN
    pending_up: str = "0000"
    pending_down: str = "0000"
    pending_cab: str = "0000"
    offset: float = 0.0
    pending: list = field(default_factory=lambda: [False] * 4)

    def bits(self, name: str) -> str:
        if name == "floor_num":
            return format(self.floor_num, "02b")
        return str(getattr(self, name))


def bit_for_floor(bits: str, floor: int) -> bool:
    """Return True if bit for 'floor' (0..3) is '1' in a (3 downto 0) string."""
    return len(bits) == 4 and bits[3 - floor] == "1"


def clean_bits(text: str, length: int) -> str:
    """Normalize VHDL logic vector text; treat non-'1' (such as U/X/Z) as '0'."""
    cleaned = "".join("1" if ch == "1" else "0" for ch in text.strip())
    if len(cleaned) != length:
        raise ValueError(f"Expected {length} bits, got '{cleaned}'")
    return cleaned


def parse_line(line: str) -> Sample:
    """
    Parse one CSV line:
      - Legacy 11 cols: step,rst,hall_up,hall_down,cab_req,floor_num,floor_led,floor_seg,door_open,moving_up,moving_down
      - SCAN 15 cols:   + dir_state,pending_up,pending_down,pending_cab
    """
    parts = [p.strip() for p in line.replace(";", ",").split(",")]
    if len(parts) not in (11, 15):
        raise ValueError(f"Expected 11 or 15 columns, got {len(parts)}")

    moving_up = int(clean_bits(parts[9], 1))
    moving_down = int(clean_bits(parts[10], 1))
    default_dir = "01" if moving_up else ("10" if moving_down else "00")

    if len(parts) == 15:
        dir_state = clean_bits(parts[11], 2)
        pending_up = clean_bits(parts[12], 4)
        pending_down = clean_bits(parts[13], 4)
        pending_cab = clean_bits(parts[14], 4)
    else:
        dir_state = default_dir
        pending_up = "0000"
        pending_down = "0000"
        pending_cab = "0000"

    return Sample(
        step=int(parts[0]),
        rst=int(clean_bits(parts[1], 1)),
        hall_up=clean_bits(parts[2], 4),
        hall_down=clean_bits(parts[3], 4),
        cab_req=clean_bits(parts[4], 4),
        floor_num=int(clean_bits(parts[5], 2), 2),
        floor_led=clean_bits(parts[6], 4),
        floor_seg=clean_bits(parts[7], 7),
        door_open=int(clean_bits(parts[8], 1)),
        moving_up=moving_up,
        moving_down=moving_down,
        dir_state=dir_state,
        pending_up=pending_up,
        pending_down=pending_down,
        pending_cab=pending_cab,
    )


def load_log_file(path: str) -> list:
    """Load valid sample lines from a simulation log file."""
    samples = []
    with open(path, "r", encoding="utf-8") as f:
        for line_no, raw in enumerate(f, start=1):
            line = raw.strip()
            if not line or line.startswith("#") or not line[0].isdigit():
                continue
            try:
                samples.append(parse_line(line))
            except ValueError as exc:
                print(f"{path}:{line_no} skipped ({exc})")
    return samples


# =====================================================================
# 3. REAL VHDL RTL SIMULATOR BACKEND (GHDL / MODELSIM)
# =====================================================================
class VhdlRtlRunner:
    """
    Compiles and runs the actual VHDL RTL files (request_reg, door_timer,
    controller, display, elevator_top) using GHDL or ModelSim (vcom/vsim).
    """

    def __init__(self, project_dir: str):
        self.project_dir = project_dir
        self.ghdl = shutil.which("ghdl")
        self.vcom = shutil.which("vcom")
        self.vsim = shutil.which("vsim")
        self.backend = None
        self.work_dir = tempfile.mkdtemp(prefix="vhdl_hud_")
        self.compiled = False
        self.last_error = ""

        if self.ghdl:
            self.backend = "ghdl"
        elif self.vcom and self.vsim:
            self.backend = "modelsim"

    @property
    def available(self) -> bool:
        return self.backend is not None

    def _missing_rtl_files(self) -> list:
        return [
            name for name in RTL_FILES
            if not os.path.isfile(os.path.join(self.project_dir, name))
        ]

    def _generate_driver_tb(self, tb_path: str, log_path: str, stimuli: list) -> None:
        vhdl_log_path = log_path.replace("\\", "/")

        stim_lines = [
            f"    drive_cycle('{rst}', \"{hu}\", \"{hd}\", \"{cab}\", cycle_idx);"
            for rst, hu, hd, cab in stimuli
        ]
        stim_block = "\n".join(stim_lines)

        tb_code = f"""library ieee;
use ieee.std_logic_1164.all;
use std.textio.all;

entity tb_hud_driver is
end entity tb_hud_driver;

architecture sim of tb_hud_driver is
  constant CLK_PERIOD : time := 10 ns;

  signal clk          : std_logic := '0';
  signal rst          : std_logic := '0';
  signal hall_up      : std_logic_vector(3 downto 0) := "0000";
  signal hall_down    : std_logic_vector(3 downto 0) := "0000";
  signal cab_req      : std_logic_vector(3 downto 0) := "0000";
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

  function slv_to_str(v : std_logic_vector) return string is
    variable s : string(1 to v'length);
    variable idx : integer := 1;
  begin
    for i in v'range loop
      case v(i) is
        when '1'    => s(idx) := '1';
        when others => s(idx) := '0';
      end case;
      idx := idx + 1;
    end loop;
    return s;
  end function;

  function sl_to_char(bit_val : std_logic) return character is
  begin
    if bit_val = '1' then
      return '1';
    else
      return '0';
    end if;
  end function;

begin
  dut : entity work.elevator_top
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

  clk <= not clk after CLK_PERIOD / 2;

  stim_proc : process
    file log_file      : text open write_mode is "{vhdl_log_path}";
    variable l         : line;
    variable cycle_idx : integer := 0;

    procedure log_current_cycle(step_num : in integer) is
    begin
      write(l, integer'image(step_num));
      write(l, string'("," & sl_to_char(rst) & ","));
      write(l, slv_to_str(hall_up) & ",");
      write(l, slv_to_str(hall_down) & ",");
      write(l, slv_to_str(cab_req) & ",");
      write(l, slv_to_str(floor_num) & ",");
      write(l, slv_to_str(floor_led) & ",");
      write(l, slv_to_str(floor_seg) & ",");
      write(l, sl_to_char(door_open) & ",");
      write(l, sl_to_char(moving_up) & ",");
      write(l, sl_to_char(moving_down) & ",");
      write(l, slv_to_str(dir_state) & ",");
      write(l, slv_to_str(pending_up) & ",");
      write(l, slv_to_str(pending_down) & ",");
      write(l, slv_to_str(pending_cab));
      writeline(log_file, l);
    end procedure;

    procedure drive_cycle(
      constant r_val   : in std_logic;
      constant hu_val  : in std_logic_vector(3 downto 0);
      constant hd_val  : in std_logic_vector(3 downto 0);
      constant cab_val : in std_logic_vector(3 downto 0);
      variable idx     : inout integer
    ) is
    begin
      rst       <= r_val;
      hall_up   <= hu_val;
      hall_down <= hd_val;
      cab_req   <= cab_val;
      wait for 1 ns;
      log_current_cycle(idx);
      wait until rising_edge(clk);
      idx := idx + 1;
    end procedure;

  begin
{stim_block}
    rst       <= '0';
    hall_up   <= "0000";
    hall_down <= "0000";
    cab_req   <= "0000";
    wait for 1 ns;
    std.env.stop;
    wait;
  end process stim_proc;
end architecture sim;
"""
        with open(tb_path, "w", encoding="utf-8") as f:
            f.write(tb_code)

    def compile_rtl(self) -> bool:
        missing = self._missing_rtl_files()
        if missing:
            self.last_error = f"Missing RTL files: {', '.join(missing)}"
            return False
        if not self.available:
            self.last_error = "No VHDL simulator (ghdl or ModelSim vcom/vsim) found in PATH."
            return False

        rtl_paths = [os.path.join(self.project_dir, name) for name in RTL_FILES]
        try:
            if self.backend == "ghdl":
                cmd = [self.ghdl, "-a", "--std=08", f"--workdir={self.work_dir}"] + rtl_paths
                res = subprocess.run(cmd, capture_output=True, text=True, check=False)
                if res.returncode != 0:
                    self.last_error = (res.stderr or res.stdout).strip()
                    return False
                self.compiled = True
                return True

            if self.backend == "modelsim":
                vlib = shutil.which("vlib")
                work_lib = os.path.join(self.work_dir, "work")
                if not os.path.exists(work_lib) and vlib:
                    subprocess.run([vlib, work_lib], capture_output=True, text=True, check=False)
                for path in rtl_paths:
                    res = subprocess.run(
                        [self.vcom, "-2008", "-work", work_lib, path],
                        capture_output=True, text=True, check=False
                    )
                    if res.returncode != 0:
                        self.last_error = (res.stderr or res.stdout).strip()
                        return False
                self.compiled = True
                return True
        except OSError as exc:
            self.last_error = str(exc)
            return False

        return False

    def simulate_cycles(self, stimuli: list) -> list:
        if not self.compiled and not self.compile_rtl():
            return []

        tb_path = os.path.join(self.work_dir, "tb_hud_driver.vhd")
        log_path = os.path.join(self.work_dir, "hud_rtl_log.txt")
        if os.path.exists(log_path):
            os.remove(log_path)

        self._generate_driver_tb(tb_path, log_path, stimuli)

        try:
            if self.backend == "ghdl":
                ana = subprocess.run(
                    [self.ghdl, "-a", "--std=08", f"--workdir={self.work_dir}", tb_path],
                    capture_output=True, text=True, check=False
                )
                if ana.returncode != 0:
                    self.last_error = (ana.stderr or ana.stdout).strip()
                    return []
                elab = subprocess.run(
                    [self.ghdl, "-e", "--std=08", f"--workdir={self.work_dir}", "tb_hud_driver"],
                    capture_output=True, text=True, check=False
                )
                if elab.returncode != 0:
                    self.last_error = (elab.stderr or elab.stdout).strip()
                    return []
                run_res = subprocess.run(
                    [self.ghdl, "-r", "--std=08", f"--workdir={self.work_dir}", "tb_hud_driver"],
                    capture_output=True, text=True, check=False
                )
                if run_res.returncode not in (0, 1):
                    self.last_error = (run_res.stderr or run_res.stdout).strip()

            elif self.backend == "modelsim":
                work_lib = os.path.join(self.work_dir, "work")
                vcom_res = subprocess.run(
                    [self.vcom, "-2008", "-work", work_lib, tb_path],
                    capture_output=True, text=True, check=False
                )
                if vcom_res.returncode != 0:
                    self.last_error = (vcom_res.stderr or vcom_res.stdout).strip()
                    return []
                do_file = os.path.join(self.work_dir, "run_hud.do")
                with open(do_file, "w", encoding="utf-8") as df:
                    df.write("run -all\nquit -f\n")
                subprocess.run(
                    [self.vsim, "-c", "-lib", work_lib, "tb_hud_driver", "-do", do_file],
                    cwd=self.work_dir, capture_output=True, text=True, check=False
                )
        except OSError as exc:
            self.last_error = str(exc)
            return []

        if not os.path.isfile(log_path):
            return []

        samples = load_log_file(log_path)
        add_motion_offsets(samples)
        add_pending_requests(samples)
        return samples


# =====================================================================
# 4. ANIMATION & STATUS HELPERS
# =====================================================================
def add_motion_offsets(samples: list) -> None:
    i = 0
    while i < len(samples):
        s = samples[i]
        if s.moving_up or s.moving_down:
            j = i
            while (
                j < len(samples)
                and samples[j].moving_up == s.moving_up
                and samples[j].moving_down == s.moving_down
                and samples[j].floor_num == s.floor_num
            ):
                j += 1
            direction = 1 if s.moving_up else -1
            for k in range(j - i):
                samples[i + k].offset = direction * (k + 1) / (j - i)
            i = j
        else:
            i += 1


def add_pending_requests(samples: list) -> None:
    pending_up = [False] * 4
    pending_down = [False] * 4
    pending_cab = [False] * 4

    for s in samples:
        has_rtl_pending = (
            s.pending_up != "0000" or s.pending_down != "0000" or s.pending_cab != "0000"
        )
        if has_rtl_pending or s.rst:
            if s.rst:
                pending_up = [False] * 4
                pending_down = [False] * 4
                pending_cab = [False] * 4
            else:
                pending_up = [bit_for_floor(s.pending_up, f) for f in range(4)]
                pending_down = [bit_for_floor(s.pending_down, f) for f in range(4)]
                pending_cab = [bit_for_floor(s.pending_cab, f) for f in range(4)]
        else:
            # Fallback for legacy 11-column logs
            for f in range(4):
                if f < 3 and bit_for_floor(s.hall_up, f):
                    pending_up[f] = True
                if f > 0 and bit_for_floor(s.hall_down, f):
                    pending_down[f] = True
                if bit_for_floor(s.cab_req, f):
                    pending_cab[f] = True
            if s.door_open:
                f = s.floor_num
                pending_cab[f] = False
                if s.dir_state == "01":
                    pending_up[f] = False
                elif s.dir_state == "10":
                    pending_down[f] = False
                else:
                    pending_up[f] = False
                    pending_down[f] = False

        s.pending = [
            pending_up[f] or pending_down[f] or pending_cab[f]
            for f in range(4)
        ]


def dir_label(s: Sample) -> str:
    return DIR_NAME_MAP.get(s.dir_state, "IDLE")


def describe_status(s: Sample) -> tuple:
    f = s.floor_num
    d = dir_label(s)
    if s.door_open and (s.moving_up or s.moving_down):
        return "SAFETY VIOLATION: cabin moving with door open!", RED
    if s.rst:
        return "RESET active - cabin returns to Floor 0", RED
    if s.door_open:
        return f"Door OPEN at Floor {f} ({d})", BLUE
    if s.moving_up:
        return f"Moving UP to Floor {min(f + 1, 3)} (SCAN)", GREEN
    if s.moving_down:
        return f"Moving DOWN to Floor {max(f - 1, 0)} (SCAN)", GREEN
    return f"IDLE at Floor {f} - dir: {d}", TEXT


def describe_inputs(s: Sample) -> str:
    pressed = []
    for f in (3, 2, 1, 0):
        if bit_for_floor(s.cab_req, f):
            pressed.append(f"Floor {f}")
        if bit_for_floor(s.hall_up, f):
            pressed.append(f"Up {f}")
        if bit_for_floor(s.hall_down, f):
            pressed.append(f"Down {f}")
    prefix = "Inputs: " + (", ".join(pressed) if pressed else "none")
    return f"{prefix}   |   Dir: {dir_label(s)} ({s.dir_state})"


# =====================================================================
# 5. SHAFT & CABIN VIEW
# =====================================================================
class ShaftView:
    TOP = 24
    SLOT_H = 126
    CABIN_H = 96
    SHAFT_X1, SHAFT_X2 = 120, 300
    CAB_X1, CAB_X2 = 140, 280

    def __init__(self, canvas: tk.Canvas):
        self.c = canvas
        self.led = {}
        self.req = {}
        self.up_arrow = {}
        self.down_arrow = {}
        self._draw_shaft()
        self._create_cabin()

    def slot_top(self, pos: float) -> float:
        return self.TOP + (3 - pos) * self.SLOT_H

    def _draw_shaft(self) -> None:
        c = self.c
        c.create_rectangle(
            self.SHAFT_X1, self.TOP, self.SHAFT_X2,
            self.TOP + 4 * self.SLOT_H, fill=PANEL, outline=LINE, width=2
        )
        for f in range(4):
            top = self.slot_top(f)
            mid = top + self.SLOT_H / 2
            if f < 3:
                c.create_line(self.SHAFT_X1, top, self.SHAFT_X2, top, fill=LINE)
            c.create_text(15, mid - 12, text=f"Floor {f}", anchor="w",
                          fill=TEXT, font=("Segoe UI", 13, "bold"))
            c.create_text(15, mid + 14, text="waiting", anchor="w",
                          fill=DIM_TEXT, font=("Segoe UI", 8))
            self.led[f] = c.create_oval(93, mid - 19, 107, mid - 5, fill=LAMP_OFF, outline=LINE)
            self.req[f] = c.create_oval(93, mid + 7, 107, mid + 21, fill=LAMP_OFF, outline=LINE)
            self.up_arrow[f] = c.create_polygon(
                335, mid - 28, 321, mid - 8, 349, mid - 8, fill=LAMP_OFF, outline=LINE
            )
            self.down_arrow[f] = c.create_polygon(
                335, mid + 28, 321, mid + 8, 349, mid + 8, fill=LAMP_OFF, outline=LINE
            )

    def _create_cabin(self) -> None:
        c = self.c
        self.body = c.create_rectangle(0, 0, 0, 0, fill=CABIN, outline="#d5d8dc", width=2)
        self.inner = c.create_rectangle(0, 0, 0, 0, fill=CABIN_IN, outline="")
        self.left_door = c.create_rectangle(0, 0, 0, 0, fill=DOOR, outline=LINE)
        self.right_door = c.create_rectangle(0, 0, 0, 0, fill=DOOR, outline=LINE)
        self.header = c.create_text(0, 0, text="", fill="white", font=("Consolas", 11, "bold"))

    def update_lamps(self, s: Sample) -> None:
        for f in range(4):
            self.c.itemconfig(self.led[f], fill=GREEN if bit_for_floor(s.floor_led, f) else LAMP_OFF)
            self.c.itemconfig(self.req[f], fill=AMBER if s.pending[f] else LAMP_OFF)
            up_active = bit_for_floor(s.hall_up, f) or bit_for_floor(s.pending_up, f)
            dn_active = bit_for_floor(s.hall_down, f) or bit_for_floor(s.pending_down, f)
            self.c.itemconfig(self.up_arrow[f], fill=AMBER if up_active else LAMP_OFF)
            self.c.itemconfig(self.down_arrow[f], fill=BLUE if dn_active else LAMP_OFF)

    def draw_cabin(self, pos: float, door_fraction: float, header_text: str) -> None:
        c = self.c
        y = self.slot_top(pos) + 24
        x1, x2 = self.CAB_X1, self.CAB_X2
        c.coords(self.body, x1, y, x2, y + self.CABIN_H)
        c.coords(self.header, (x1 + x2) / 2, y + 12)
        c.itemconfig(self.header, text=header_text)
        ix1, ix2, iy1, iy2 = x1 + 8, x2 - 8, y + 26, y + self.CABIN_H - 6
        c.coords(self.inner, ix1, iy1, ix2, iy2)
        panel = (ix2 - ix1) / 2 * (1 - 0.9 * door_fraction)
        c.coords(self.left_door, ix1, iy1, ix1 + panel, iy2)
        c.coords(self.right_door, ix2 - panel, iy1, ix2, iy2)


# =====================================================================
# 6. SIGNAL & 7-SEGMENT PANEL
# =====================================================================
class SignalPanel:
    ROWS = [
        ("rst",         RED,   [""]),
        ("dir_state",   BLUE,  ["1", "0"]),
        ("hall_up",     AMBER, ["3", "2", "1", "0"]),
        ("hall_down",   BLUE,  ["3", "2", "1", "0"]),
        ("cab_req",     AMBER, ["3", "2", "1", "0"]),
        ("floor_num",   BLUE,  ["1", "0"]),
        ("floor_led",   GREEN, ["3", "2", "1", "0"]),
        ("floor_seg",   RED,   ["g", "f", "e", "d", "c", "b", "a"]),
        ("door_open",   BLUE,  [""]),
        ("moving_up",   GREEN, [""]),
        ("moving_down", GREEN, [""]),
    ]
    SEGMENTS = {
        "a": (10, 0, 50, 10),
        "b": (50, 10, 60, 50),
        "c": (50, 60, 60, 100),
        "d": (10, 100, 50, 110),
        "e": (0, 60, 10, 100),
        "f": (0, 10, 10, 50),
        "g": (10, 50, 50, 60),
    }
    SEG_ORDER = ["g", "f", "e", "d", "c", "b", "a"]

    def __init__(self, canvas: tk.Canvas):
        self.c = canvas
        self.lamps = {}
        self.values = {}
        self.seg_items = {}
        self._build_rows()
        self._build_seven_segment()

    def _build_rows(self) -> None:
        c = self.c
        c.create_text(10, 12, text="signal", anchor="w", fill=DIM_TEXT, font=("Segoe UI", 9))
        c.create_text(335, 12, text="value", anchor="w", fill=DIM_TEXT, font=("Segoe UI", 9))
        for row, (name, color, labels) in enumerate(self.ROWS):
            y = 36 + row * 32
            c.create_text(10, y, text=name, anchor="w", fill=TEXT, font=("Consolas", 11, "bold"))
            items = []
            for k, label in enumerate(labels):
                x = 135 + k * 29
                lamp = c.create_oval(x - 10, y - 10, x + 10, y + 10, fill=LAMP_OFF, outline=LINE)
                c.create_text(x, y, text=label, fill="#101418", font=("Consolas", 8, "bold"))
                items.append(lamp)
            self.lamps[name] = items
            self.values[name] = c.create_text(335, y, text="", anchor="w",
                                              fill=TEXT, font=("Consolas", 11))

    def _build_seven_segment(self) -> None:
        c = self.c
        ox, oy = 450, 58
        c.create_text(ox + 30, 24, text="floor_seg", fill=DIM_TEXT, font=("Segoe UI", 9))
        c.create_rectangle(ox - 15, oy - 12, ox + 75, oy + 122, fill="#14171d", outline=LINE)
        for seg, (x1, y1, x2, y2) in self.SEGMENTS.items():
            self.seg_items[seg] = c.create_rectangle(
                ox + x1, oy + y1, ox + x2, oy + y2, fill=LAMP_OFF, outline=""
            )

    def update(self, s: Sample) -> None:
        for name, color, _ in self.ROWS:
            text = s.bits(name)
            for lamp, ch in zip(self.lamps[name], text):
                self.c.itemconfig(lamp, fill=color if ch == "1" else LAMP_OFF)
            if name == "floor_num":
                display_text = f"{text} (= {s.floor_num})"
            elif name == "dir_state":
                display_text = f"{text} ({dir_label(s)})"
            else:
                display_text = text
            self.c.itemconfig(self.values[name], text=display_text)
        for seg, ch in zip(self.SEG_ORDER, s.floor_seg):
            self.c.itemconfig(self.seg_items[seg], fill=RED if ch == "1" else LAMP_OFF)


# =====================================================================
# 7. MAIN HUD APPLICATION
# =====================================================================
class HudApp:
    def __init__(self, root: tk.Tk, rtl_runner: VhdlRtlRunner, log_samples: list, log_source: str):
        self.root = root
        self.rtl = rtl_runner
        self.stimuli_history = [(1, "0000", "0000", "0000")] + [(0, "0000", "0000", "0000")] * 4

        if log_samples:
            self.mode = "log_replay"
            self.samples = log_samples
            source_text = f"Mode: Log Replay ({log_source})"
        elif self.rtl.available:
            self.mode = "vhdl_rtl"
            self.samples = self.rtl.simulate_cycles(self.stimuli_history)
            source_text = f"Mode: Real VHDL RTL via {self.rtl.backend.upper()}"
        else:
            self.mode = "unavailable"
            self.samples = []
            source_text = f"Mode: Unavailable ({self.rtl.last_error})"

        self.index = 0
        self.playing = False
        self.ms_in_step = 0
        self.cabin_pos = 0.0
        self.door_frac = 0.0
        self.target_pos = 0.0
        self.target_door = 0.0

        root.title("4-Floor VHDL Elevator Controller HUD")
        root.configure(bg=BG)
        self._build_layout(source_text)

        if self.samples:
            self.show_step(0, snap=True)
        else:
            self.status_label.config(text="No VHDL log or simulator available", fg=RED)
            self.step_label.config(text=self.rtl.last_error)

        self.animate()

    def _make_floor_vector(self, floor: int) -> str:
        bits = ["0", "0", "0", "0"]
        bits[3 - floor] = "1"
        return "".join(bits)

    def _extend_rtl_cycles(self, extra_stimuli: list) -> bool:
        """Append stimuli, re-run VHDL RTL simulation, and keep current playback position."""
        if not self.rtl.available:
            return False
        prev_index = self.index
        self.stimuli_history.extend(extra_stimuli)
        new_samples = self.rtl.simulate_cycles(self.stimuli_history)
        if not new_samples:
            self.status_label.config(text="VHDL simulation error (see console)", fg=RED)
            print(self.rtl.last_error)
            return False
        self.samples = new_samples
        self.index = min(prev_index, len(self.samples) - 1)
        return True

    def _inject_pulse(self, hu: str = "0000", hd: str = "0000", cab: str = "0000") -> None:
        """Inject a 1-cycle input pulse at the current clock step and continue simulation."""
        if self.mode == "log_replay":
            if not self.rtl.available:
                return
            self.mode = "vhdl_rtl"
            self.stimuli_history = [(0, "0000", "0000", "0000")] * max(1, self.index + 1)
            self.source_label.config(text=f"Mode: Real VHDL RTL via {self.rtl.backend.upper()}")

        target_len = self.index + 1
        if len(self.stimuli_history) < target_len:
            self.stimuli_history.extend([(0, "0000", "0000", "0000")] * (target_len - len(self.stimuli_history)))
        else:
            self.stimuli_history = self.stimuli_history[:target_len]

        pulse_and_wait = [(0, hu, hd, cab)] + [(0, "0000", "0000", "0000")] * CHUNK_CYCLES
        if not self._extend_rtl_cycles(pulse_and_wait):
            return

        self.playing = True
        self.ms_in_step = 0
        self.show_step(self.index)

    def press_floor(self, floor: int) -> None:
        """Inject a cabin request (cab_req) for 'floor' (0..3)."""
        self._inject_pulse(cab=self._make_floor_vector(floor))

    def press_hall(self, direction: str, floor: int) -> None:
        """Inject a hall call request ('up' for floors 0..2, 'down' for floors 1..3)."""
        if direction == "up" and 0 <= floor < 3:
            self._inject_pulse(hu=self._make_floor_vector(floor))
        elif direction == "down" and 0 < floor <= 3:
            self._inject_pulse(hd=self._make_floor_vector(floor))

    def trigger_reset(self) -> None:
        if self.mode == "log_replay":
            self.playing = False
            if self.samples:
                self.show_step(0, snap=True)
            return

        if not self.rtl.available:
            return

        self.stimuli_history = [
            (1, "0000", "0000", "0000"),
            (1, "0000", "0000", "0000"),
            (0, "0000", "0000", "0000"),
            (0, "0000", "0000", "0000"),
        ]
        new_samples = self.rtl.simulate_cycles(self.stimuli_history)
        if new_samples:
            self.samples = new_samples
            self.show_step(0, snap=True)
            self.playing = False

    def _build_layout(self, source_text: str) -> None:
        top = tk.Frame(self.root, bg=BG)
        top.pack(padx=10, pady=(8, 4))

        shaft_canvas = tk.Canvas(top, width=380, height=550, bg=BG, highlightthickness=0)
        shaft_canvas.grid(row=0, column=0, rowspan=2, padx=(0, 10))
        self.shaft = ShaftView(shaft_canvas)

        info = tk.Frame(top, bg=PANEL, width=560, height=112)
        info.grid(row=0, column=1, sticky="we")
        info.grid_propagate(False)
        self.step_label = tk.Label(info, bg=PANEL, fg=DIM_TEXT, font=("Segoe UI", 11), anchor="w")
        self.step_label.place(x=12, y=6)
        self.status_label = tk.Label(info, bg=PANEL, fg=TEXT, font=("Segoe UI", 18, "bold"), anchor="w")
        self.status_label.place(x=12, y=30)
        self.input_label = tk.Label(info, bg=PANEL, fg=AMBER, font=("Segoe UI", 11), anchor="w")
        self.input_label.place(x=12, y=64)
        self.source_label = tk.Label(info, text=source_text, bg=PANEL, fg=DIM_TEXT, font=("Segoe UI", 9), anchor="w")
        self.source_label.place(x=12, y=88)

        signal_canvas = tk.Canvas(top, width=560, height=375, bg=PANEL, highlightthickness=0)
        signal_canvas.grid(row=1, column=1, pady=(8, 0), sticky="n")
        self.signals = SignalPanel(signal_canvas)

        btn_frame = tk.LabelFrame(
            self.root, text=" Controls (Cabin & Hall Calls) ",
            bg=PANEL, fg=TEXT, font=("Segoe UI", 10, "bold"), padx=10, pady=6
        )
        btn_frame.pack(fill="x", padx=12, pady=(0, 6))

        # Row 1: Cabin buttons (cab_req)
        cab_row = tk.Frame(btn_frame, bg=PANEL)
        cab_row.pack(anchor="center", pady=2)
        tk.Label(cab_row, text="Cabin:", width=10, anchor="e", bg=PANEL, fg=TEXT,
                 font=("Segoe UI", 10, "bold")).pack(side="left", padx=(0, 6))
        for f in range(4):
            tk.Button(
                cab_row, text=f"Floor {f}", width=9, height=1, bg="#3d4657", fg="white",
                font=("Segoe UI", 10, "bold"),
                command=lambda fl=f: self.press_floor(fl)
            ).pack(side="left", padx=5)

        # Row 2: Hall Up buttons (hall_up: floors 0..2)
        up_row = tk.Frame(btn_frame, bg=PANEL)
        up_row.pack(anchor="center", pady=2)
        tk.Label(up_row, text="Hall Up:", width=10, anchor="e", bg=PANEL, fg=AMBER,
                 font=("Segoe UI", 10, "bold")).pack(side="left", padx=(0, 6))
        for f in range(3):
            tk.Button(
                up_row, text=f"\u25B2 Up {f}", width=9, height=1, bg="#4a4030", fg=AMBER,
                font=("Segoe UI", 10, "bold"),
                command=lambda fl=f: self.press_hall("up", fl)
            ).pack(side="left", padx=5)

        # Row 3: Hall Down buttons (hall_down: floors 1..3)
        down_row = tk.Frame(btn_frame, bg=PANEL)
        down_row.pack(anchor="center", pady=2)
        tk.Label(down_row, text="Hall Down:", width=10, anchor="e", bg=PANEL, fg=BLUE,
                 font=("Segoe UI", 10, "bold")).pack(side="left", padx=(0, 6))
        for f in range(1, 4):
            tk.Button(
                down_row, text=f"\u25BC Down {f}", width=9, height=1, bg="#2c3e50", fg=BLUE,
                font=("Segoe UI", 10, "bold"),
                command=lambda fl=f: self.press_hall("down", fl)
            ).pack(side="left", padx=5)

        bar = tk.Frame(self.root, bg=BG)
        bar.pack(pady=(0, 8))
        for label, cmd in [
            ("Play", self.play),
            ("Pause", self.pause),
            ("Next Step", self.next_step),
            ("Reset", self.trigger_reset),
        ]:
            tk.Button(bar, text=label, width=10, command=cmd, font=("Segoe UI", 10, "bold")).pack(
                side="left", padx=5
            )

        tk.Label(bar, text="Speed:", bg=BG, fg=TEXT, font=("Segoe UI", 10)).pack(
            side="left", padx=(18, 4)
        )
        self.speed = tk.Scale(
            bar, from_=0.5, to=10, resolution=0.5, orient="horizontal",
            length=180, bg=BG, fg=TEXT, highlightthickness=0
        )
        self.speed.set(3)
        self.speed.pack(side="left")

        self.root.bind("<space>", lambda _e: self.pause() if self.playing else self.play())
        self.root.bind("<Right>", lambda _e: self.next_step())

    def play(self) -> None:
        if not self.samples:
            return
        if self.mode == "log_replay" and self.index >= len(self.samples) - 1:
            self.show_step(0, snap=True)
        self.playing = True

    def pause(self) -> None:
        self.playing = False

    def next_step(self) -> None:
        self.playing = False
        self.go_next()

    def go_next(self) -> None:
        if self.index + 1 < len(self.samples):
            self.show_step(self.index + 1)
            return

        if self.mode == "vhdl_rtl" and self._extend_rtl_cycles([(0, "0000", "0000", "0000")] * CHUNK_CYCLES):
            if self.index + 1 < len(self.samples):
                self.show_step(self.index + 1)
                return

        self.playing = False

    def step_interval_ms(self) -> float:
        return 1000.0 / self.speed.get()

    def show_step(self, index: int, snap: bool = False) -> None:
        self.index = index
        s = self.samples[index]
        message, color = describe_status(s)
        self.step_label.config(
            text=f"Clock cycle {s.step}     (sample {index + 1} of {len(self.samples)} | {self.mode})"
        )
        self.status_label.config(text=message, fg=color)
        self.input_label.config(text=describe_inputs(s))
        self.signals.update(s)
        self.shaft.update_lamps(s)

        self.target_pos = s.floor_num + s.offset
        self.target_door = 1.0 if s.door_open else 0.0
        if snap:
            self.cabin_pos, self.door_frac = self.target_pos, self.target_door
            self.ms_in_step = 0

    def animate(self) -> None:
        if self.playing and self.samples:
            self.ms_in_step += FRAME_MS
            if self.ms_in_step >= self.step_interval_ms():
                self.ms_in_step = 0
                self.go_next()

        if self.samples:
            alpha = 1 - 0.05 ** (FRAME_MS / self.step_interval_ms())
            self.cabin_pos += (self.target_pos - self.cabin_pos) * alpha
            self.door_frac += (self.target_door - self.door_frac) * alpha

            s = self.samples[self.index]
            direction = dir_label(s)
            if direction == "IDLE" and (s.moving_up or s.moving_down):
                direction = "UP" if s.moving_up else "DOWN"
            arrow = {"UP": "\u25B2", "DOWN": "\u25BC", "IDLE": "\u25A0"}.get(direction, "\u25A0")
            self.shaft.draw_cabin(
                self.cabin_pos, self.door_frac, f"{arrow} {direction}  {s.floor_num}"
            )

        self.root.after(FRAME_MS, self.animate)


# =====================================================================
# 8. ENTRY POINT
# =====================================================================
def find_existing_log(project_dir: str) -> tuple:
    candidates = [sys.argv[1]] if len(sys.argv) > 1 else [
        os.path.join(project_dir, LOG_NAME),
        os.path.join(os.getcwd(), LOG_NAME),
    ]
    for path in candidates:
        if os.path.isfile(path):
            samples = load_log_file(path)
            if samples:
                add_motion_offsets(samples)
                add_pending_requests(samples)
                return samples, path
    return [], ""


def main() -> None:
    project_dir = os.path.dirname(os.path.abspath(__file__))
    log_samples, log_source = find_existing_log(project_dir)
    rtl_runner = VhdlRtlRunner(project_dir)

    root = tk.Tk()
    HudApp(root, rtl_runner, log_samples, log_source)
    root.mainloop()


if __name__ == "__main__":
    main()