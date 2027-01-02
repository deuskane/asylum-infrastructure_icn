<!-- README model: https://github.com/deuskane/asylum-project/blob/main/doc/readme-model.md -->
[![Version](https://img.shields.io/github/v/tag/deuskane/asylum-infrastructure_icn?filter=asylum-infrastructure-icn-*&label=version&color=blue)](https://github.com/deuskane/asylum-infrastructure_icn/tags)
[![License](https://img.shields.io/github/license/deuskane/asylum-infrastructure_icn)](LICENSE)

[![CI](https://github.com/deuskane/asylum-infrastructure_icn/actions/workflows/ci.yml/badge.svg)](https://github.com/deuskane/asylum-infrastructure_icn/actions/workflows/ci.yml)
[![lint](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-infrastructure_icn%2Fbadges%2Flint.json)](https://github.com/deuskane/asylum-infrastructure_icn/actions/workflows/ci.yml)
[![sim](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-infrastructure_icn%2Fbadges%2Fsim.json)](https://github.com/deuskane/asylum-infrastructure_icn/actions/workflows/ci.yml)
[![syn](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-infrastructure_icn%2Fbadges%2Fsyn.json)](https://github.com/deuskane/asylum-infrastructure_icn/actions/workflows/ci.yml)

# SBI interconnect

**A small, readable bus interconnect in VHDL: N masters to M targets on the SBI bus, fixed-priority or round-robin arbitration, binary or one-hot address decoding, default slave and optional pipe stages.**

Part of the [Asylum project](https://github.com/deuskane/asylum-project), a collection of small IP cores, written to be read and learned from.

## Table of Contents

1. [Overview](#overview)
2. [Features](#features)
3. [Block Diagram](#block-diagram)
4. [Getting Started](#getting-started)
5. [Hardware Interfaces](#hardware-interfaces)
6. [Configuration](#configuration)
7. [Resources](#resources)
8. [Theory of Operation](#theory-of-operation)
9. [Registers](#registers)
10. [Programmer's Guide](#programmers-guide)
11. [Design Verification](#design-verification)
12. [Dependencies and Related IPs](#dependencies-and-related-ips)
13. [License](#license)

## Overview

`sbi_icn` connects the SBI masters of a design (CPU, DMA...) to its SBI targets (memories, peripherals). An arbiter grants the bus to one master at a time. The address of the access selects the target, which receives only its local address. The response goes back to the granted master. An access that hits no target goes to a default slave.

A second entity, `sbi_cdc`, connects a master and a target that have different clocks.

## Features

- Any number of masters, with a fixed-priority or round-robin arbitration
- Any number of targets, each with its base address and its range, down to a single register
- Address decoding `"binary"` or `"one_hot"`
- Response merge by OR or by multiplexer
- Default slave for the unmapped addresses, internal or external on the last target port
- Two clock cycles per access with no wait state and no pipe stage
- Optional register stage on the master ports and on each target port, to cut the timing paths
- In simulation: report of the address map, and stop on an invalid one
- `sbi_cdc`: SBI link between two unrelated clocks, with one reset per side

## Block Diagram

![Block diagram of sbi_icn](doc/icn-Overview.png)

## Getting Started

Add `asylum:infrastructure:icn` to the `depend` list of your core (FuseSoC setup: [using an Asylum IP](https://github.com/deuskane/asylum-project/blob/main/doc/using-an-ip.md)), then instantiate `sbi_icn`:

```vhdl
library asylum;
use     asylum.sbi_pkg.all;
use     asylum.icn_pkg.all;

  -- Target 0: 0x00-0x3F, target 1: 0x40-0x7F, target 2: 0x80-0x87, others: default slave
  ins_icn : sbi_icn
    generic map
    ( NAME                 => "ICN0"
     ,NB_MASTER            => 2
     ,MASTER_SEL           => "roundrobin"
     ,NB_TARGET            => 3
     ,TARGET_ID            => (x"00", x"40", x"80")
     ,TARGET_ADDR_WIDTH    => (6, 6, 3)
     ,TARGET_ADDR_ENCODING => "binary"
    )
    port map
    ( clk_i                => clk
     ,cke_i                => '1'
     ,arst_b_i             => arst_b
     ,sbi_inis_i           => mst_inis   -- sbi_inis_t(1 downto 0)(addr(7 downto 0), wdata(7 downto 0))
     ,sbi_tgts_o           => mst_tgts   -- sbi_tgts_t(1 downto 0)(rdata(7 downto 0))
     ,sbi_inis_o           => tgt_inis   -- sbi_inis_t(2 downto 0)(addr(7 downto 0), wdata(7 downto 0))
     ,sbi_tgts_i           => tgt_tgts   -- sbi_tgts_t(2 downto 0)(rdata(7 downto 0))
    );
```

## Hardware Interfaces

Top-level entity: **`sbi_icn`** ([hdl/sbi_icn.vhd](hdl/sbi_icn.vhd)).

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Clock, reset | `clk_i` | in | std_logic | Clock, the only clock of the IP |
| | `cke_i` | in | std_logic | Clock enable of the arbiter and of the pipe stages (see [Clock enable](#clock-enable)) |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low |
| Bus, masters | `sbi_inis_i` | in | sbi_inis_t(NB_MASTER-1 downto 0) | SBI requests of the masters: addresses of any width, 8-bit data |
| | `sbi_tgts_o` | out | sbi_tgts_t(NB_MASTER-1 downto 0) | SBI responses to the masters. Only the granted master gets `ready` |
| Bus, targets | `sbi_inis_o` | out | sbi_inis_t(NB_TARGET-1 downto 0) | SBI requests to the targets, with the same widths as `sbi_inis_i` |
| | `sbi_tgts_i` | in | sbi_tgts_t(NB_TARGET-1 downto 0) | SBI responses of the targets. `info` is used only in the simulation reports |

Only `cs` is decoded: `re`, `we` and `wdata` go to every target. The local address is extended with zeros to the width of the bus.

`ready` never depends on `cs` in the same cycle: the address alone selects the response. A master must ignore `ready` while its `cs` is 0. A target may drive any `ready` while its `cs` is 0.

### sbi_pipe: register stage of one SBI link

[hdl/sbi_pipe.vhd](hdl/sbi_pipe.vhd) registers the request and the response of one SBI link. `sbi_icn` uses it for its pipe stages. It adds 2 clock cycles to each access.

| Generic | Type | Default | Description |
|---------|------|---------|-------------|
| `NAME` | string | `"sbi_icn"` | Prefix of the simulation reports |
| `ENABLE` | boolean | `true` | `false`: no register, the ports are connected directly |
| `VERBOSE` | boolean | `false` | Simulation only. `true`: report of every access |

| Name | Direction | Description |
|------|-----------|-------------|
| `clk_i`, `cke_i`, `arst_b_i` | in | Clock, clock enable, asynchronous reset active low |
| `sbi_ini_i`, `sbi_tgt_o` | in, out | Request and response, master side |
| `sbi_ini_o`, `sbi_tgt_i` | out, in | Request and response, target side |

### sbi_cdc: SBI link between two clocks

[hdl/sbi_cdc.vhd](hdl/sbi_cdc.vhd) gives the accesses of a master on `s_clk_i` to a target on `m_clk_i`, one at a time. The two clocks have no relation. See [Clock domain crossing](#clock-domain-crossing).

| Generic | Type | Default | Description |
|---------|------|---------|-------------|
| `NAME` | string | `"sbi_cdc"` | Name given to the master in `info` |

| Name | Direction | Description |
|------|-----------|-------------|
| `s_clk_i`, `s_arst_b_i` | in | Clock and asynchronous reset, active low, of the master side |
| `s_sbi_ini_i`, `s_sbi_tgt_o` | in, out | Request and response, master side |
| `m_clk_i`, `m_arst_b_i` | in | Clock and asynchronous reset, active low, of the target side |
| `m_sbi_ini_o`, `m_sbi_tgt_i` | out, in | Request and response, target side |

## Configuration

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `NAME` | string | `"sbi_icn"` | Instance name, given to the masters in `info` instead of the name of the target. Prefix of the simulation reports |
| `NB_MASTER` | positive | `1` | Number of master ports |
| `MASTER_SEL` | string | `"fix"` | Arbitration: `"fix"` (lowest index first) or `"roundrobin"` |
| `NB_TARGET` | positive | `1` | Number of target ports, the external default slave included |
| `TARGET_SEL` | string | `"or"` | Response merge. `"or"`: OR of the responses, forced to 0 for the targets not selected. `"mux"`: response of the selected target |
| `TARGET_ID` | sbi_addrs_t | none | Per target: base address (`"binary"`) or select bit (`"one_hot"`), as wide as the address of the bus |
| `TARGET_ADDR_WIDTH` | naturals_t | none | Per target: number of local address bits. 0 for a single register |
| `TARGET_ADDR_ENCODING` | string | none | `"binary"` or `"one_hot"`: see [Address decoding](#address-decoding) |
| `INTERNAL_DEFAULT_SLAVE` | boolean | `true` | `false`: the last target port is the default slave |
| `PIPEOUT_ENABLE` | std_logic_vector(NB_TARGET-1 downto 0) | `(others => '0')` | Bit t at `'1'`: pipe stage on the target port t |
| `PIPEIN_ENABLE` | std_logic | `'0'` | `'1'`: pipe stage on every master port |

Rules of the address map:

- `"binary"`: `TARGET_ID` is a multiple of `2**TARGET_ADDR_WIDTH`, and the ranges do not overlap.
- `"one_hot"`: `TARGET_ID` has a single bit at 1, different for each target. The local address bits of every target are below all these select bits.
- External default slave: `"binary"` decoding, at least 2 target ports. The last target has `TARGET_ID` 0 and a `TARGET_ADDR_WIDTH` equal to the width of the address.

> [!NOTE]
> A simulation checks these rules at its start, and stops with a failure if the map is wrong. The synthesis does not check them.

## Resources

**SkyWater sky130, version 1.6.0**

| Rule | Description | Objective | Area (µm²) | kGE | Fmax (MHz) |
|---|---|---|---|---|---|
| `syn_default` | `sbi_icn`, `NB_TARGET = 10` | speed<br>area | 774<br>661 | 0.21<br>0.18 | 634.8<br>413.5 |
| `syn_picosoc_icn1` | `sbi_icn`, `NB_TARGET = 3`, `INTERNAL_DEFAULT_SLAVE = false` | speed<br>area | 275<br>223 | 0.07<br>0.06 | 808.5<br>501.1 |
| `syn_picosoc_rr` | `sbi_icn`, `NB_MASTER = 2`, `MASTER_SEL = "roundrobin"`, `NB_TARGET = 10` | speed<br>area | 1189<br>895 | 0.32<br>0.24 | 489.9<br>328.4 |
| `syn_tb` | `sbi_icn`, `NB_MASTER = 2`, `MASTER_SEL = "roundrobin"`, `NB_TARGET = 3`, `TARGET_SEL = "mux"` | speed<br>area | 598<br>492 | 0.16<br>0.13 | 742.6<br>493.9 |
| `syn_tb_pipe` | `sbi_icn`, `NB_MASTER = 2`, `MASTER_SEL = "roundrobin"`, `NB_TARGET = 3`, `TARGET_SEL = "mux"`, `PIPEOUT_ENABLE = "111"`, `PIPEIN_ENABLE = '1'` | speed<br>area | 6411<br>6013 | 1.71<br>1.60 | 441.5<br>329.1 |
| `syn_one_hot` | `sbi_icn`, `NB_MASTER = 3`, `NB_TARGET = 4`, `TARGET_ADDR_ENCODING = "one_hot"` | speed<br>area | 739<br>629 | 0.20<br>0.17 | 545.6<br>448.0 |
| `syn_width0` | `sbi_icn`, `NB_TARGET = 3`, `TARGET_ADDR_WIDTH = (0, 0, 7)` | speed<br>area | 273<br>230 | 0.07<br>0.06 | 824.6<br>526.1 |
| `syn_cdc_addr8` | `sbi_cdc`, 8-bit addresses | speed<br>area | -<br>1159 | -<br>0.31 | -<br>- |
| `syn_cdc_addr32` | `sbi_cdc`, 32-bit addresses | speed<br>area | -<br>1861 | -<br>0.50 | -<br>- |

**Lattice ECP5, version 1.6.0**

| Rule | Description | Objective | LUT4 | FF | CCU2C | LUTRAM | MUX | BRAM | DSP | Fmax (MHz) |
|---|---|---|---|---|---|---|---|---|---|---|
| `syn_default` | `sbi_icn`, `NB_TARGET = 10` | speed<br>area | 175<br>96 | 1<br>1 | 0<br>0 | 0<br>0 | 97<br>11 | 0<br>0 | 0<br>0 | 179.6<br>136.7 |
| `syn_picosoc_icn1` | `sbi_icn`, `NB_TARGET = 3`, `INTERNAL_DEFAULT_SLAVE = false` | speed<br>area | 40<br>26 | 1<br>1 | 0<br>0 | 0<br>0 | 25<br>8 | 0<br>0 | 0<br>0 | 258.1<br>227.1 |
| `syn_picosoc_rr` | `sbi_icn`, `NB_MASTER = 2`, `MASTER_SEL = "roundrobin"`, `NB_TARGET = 10` | speed<br>area | 308<br>123 | 3<br>3 | 0<br>0 | 0<br>0 | 190<br>11 | 0<br>0 | 0<br>0 | 162.4<br>123.7 |
| `syn_tb` | `sbi_icn`, `NB_MASTER = 2`, `MASTER_SEL = "roundrobin"`, `NB_TARGET = 3`, `TARGET_SEL = "mux"` | speed<br>area | 71<br>53 | 3<br>3 | 0<br>0 | 0<br>0 | 25<br>0 | 0<br>0 | 0<br>0 | 286.0<br>219.4 |
| `syn_tb_pipe` | `sbi_icn`, `NB_MASTER = 2`, `MASTER_SEL = "roundrobin"`, `NB_TARGET = 3`, `TARGET_SEL = "mux"`, `PIPEOUT_ENABLE = "111"`, `PIPEIN_ENABLE = '1'` | speed<br>area | 261<br>158 | 157<br>157 | 0<br>0 | 0<br>0 | 104<br>9 | 0<br>0 | 0<br>0 | 205.9<br>137.6 |
| `syn_one_hot` | `sbi_icn`, `NB_MASTER = 3`, `NB_TARGET = 4`, `TARGET_ADDR_ENCODING = "one_hot"` | speed<br>area | 85<br>82 | 3<br>3 | 0<br>0 | 0<br>0 | 32<br>27 | 0<br>0 | 0<br>0 | 214.0<br>193.3 |
| `syn_width0` | `sbi_icn`, `NB_TARGET = 3`, `TARGET_ADDR_WIDTH = (0, 0, 7)` | speed<br>area | 37<br>28 | 1<br>1 | 0<br>0 | 0<br>0 | 9<br>1 | 0<br>0 | 0<br>0 | 230.4<br>206.2 |
| `syn_cdc_addr8` | `sbi_cdc`, 8-bit addresses | speed<br>area | -<br>24 | -<br>39 | -<br>0 | -<br>0 | -<br>0 | -<br>0 | -<br>0 | -<br>- |
| `syn_cdc_addr32` | `sbi_cdc`, 32-bit addresses | speed<br>area | -<br>24 | -<br>63 | -<br>0 | -<br>0 | -<br>0 | -<br>0 | -<br>0 | -<br>- |

[How the figures are measured](https://github.com/deuskane/asylum-project/blob/main/doc/resources.md). The address maps are in [syn/sbi_icn_wrapper.vhd](syn/sbi_icn_wrapper.vhd); the decoding is `"binary"` unless the row says otherwise. The measure already puts registers around `sbi_icn`: the Fmax of `syn_tb_pipe` does not show the paths that the pipe stages cut in a design. `sbi_cdc` has two clocks: its Fmax is not measured.

## Theory of Operation

| File | Unit | Role |
|------|------|------|
| [hdl/sbi_icn.vhd](hdl/sbi_icn.vhd) | `sbi_icn` | Top level: connects the units below, checks the address map in simulation |
| [hdl/sbi_icn_mux_mst.vhd](hdl/sbi_icn_mux_mst.vhd) | `sbi_icn_mux_mst` | Arbiter and request multiplexer |
| [hdl/sbi_wrapper_target.vhd](hdl/sbi_wrapper_target.vhd) | `sbi_wrapper_target` | Address decoder of one target |
| [hdl/sbi_default_slave.vhd](hdl/sbi_default_slave.vhd) | `sbi_default_slave` | Internal default slave |
| [hdl/sbi_icn_mux_tgt.vhd](hdl/sbi_icn_mux_tgt.vhd) | `sbi_icn_mux_tgt` | Response merge |
| [hdl/sbi_pipe.vhd](hdl/sbi_pipe.vhd) | `sbi_pipe` | Optional register stage |
| [hdl/sbi_cdc.vhd](hdl/sbi_cdc.vhd) | `sbi_cdc` | Link between two clocks, not used by `sbi_icn` |
| [hdl/icn_pkg.vhd](hdl/icn_pkg.vhd) | `icn_pkg` | Package with the components of these units |

### Arbitration

![Two masters request in the same cycle](doc/icn-arbitration.svg)

The arbiter grants a master on a clock edge where the bus is idle (`busy = 0`). The request then reaches its target, and the bus is released on the edge where the target answers `ready = 1`. The grant cycle is there even with a single master. There is no timeout: while a target keeps `ready = 0`, all the masters wait, even for another target.

- `"fix"`: the lowest index wins. Master 0 keeps the bus as long as it requests back-to-back, except with `PIPEIN_ENABLE = '1'`: the pipe stage leaves idle cycles between its requests.
- `"roundrobin"`: the search starts after the last granted master, so the masters are served in turn. After reset, it starts from master 0.

### Latency

On an idle bus, a master gets `ready` in this number of cycles, the cycle of the request included:

`2 + wait states of the target + 2 per pipe stage on the path`

The path crosses the pipe stage of the master ports and the one of the target port. The internal default slave has no wait state and no target port.

### Address decoding

- `"binary"`: a target is selected when the address bits above its local address are equal to those of `TARGET_ID`. Its range is `TARGET_ID` to `TARGET_ID + 2**TARGET_ADDR_WIDTH - 1`.
- `"one_hot"`: a target is selected when its select bit is 1 in the address. The other address bits are not compared, so the decoder is a single gate.

> [!WARNING]
> With `"one_hot"`, an address with several select bits at 1 selects several targets: a write goes to all of them. Software must not use these addresses.

### Default slave

- Internal: it answers at once. A read returns 0 and a write is ignored. In simulation, each access is reported.
- External: the last target port gets the accesses that no other target claims, with their full address. Connect a second interconnect there to get a hierarchical address map; it adds its own grant cycle.

### Aborted transfer

> [!WARNING]
> A master must keep its request unchanged until `ready`. If it drops `cs` before, a write may still be done.

The interconnect recovers from an early release of `cs`, for example when a master is reset during an access. The arbiter releases the bus on the next edge, so the other masters are not blocked. A pipe stage that has already taken the request completes it with the target, then drops the response: the next access gets its own response. With `PIPEIN_ENABLE = '1'`, the bus is thus released only when the target has answered. A warning reports the abort in simulation.

### Clock enable

`cke_i = 0` freezes the arbiter and the pipe stages: no new grant, and `cs` and `ready` keep their value at the output of a pipe stage. The masters and the targets must therefore use the same clock enable. Otherwise, they can take the same access or the same response twice.

Without a pipe stage, the path between the granted master and its target is combinational: a target can answer while `cke_i = 0`.

### Clock domain crossing

`sbi_cdc` uses a handshake. Only three bits cross through a synchronizer: `req`, `idle` and `done`.

| Step | Master side | | Target side |
|------|-------------|---|-------------|
| 1 | Stores the request, `req = 1` | → | |
| 2 | | ← | `idle = 0`, does the access |
| 3 | | ← | Stores the read data, `done = 1` |
| 4 | Gives `ready`, `req = 0` | → | |
| 5 | | ← | `done = 0`, then `idle = 1`: ready for the next access |

- **Latency**: without wait state of the target, the master gets `ready` after about 4 to 5 cycles of each clock. An access just after another one also waits for step 5.
- **Interrupts**: the master gets `ready` after the target has changed its state. A flag cleared by the access is already at 0 in a register of the target side.
- **Abort**: if the master drops `cs` before `ready`, the target still does the access, and its response is dropped.
- **Resets**: one side can be reset alone. After a reset of the master side, the access in progress ends on the target side before the next one starts. During a reset of the target side, the access waits; it starts again from its beginning after the reset, so the target can see it twice. A reset lasts at least 5 cycles of the slowest clock, and each side needs a reset released on its own clock.

> [!IMPORTANT]
> Timing constraints: the two clocks are asynchronous, so the tool must not time the paths between them. The request and the read data have no synchronizer: they are stable before the other side reads them, if their delay is below 2 cycles of the clock that reads them (`set_max_delay -datapath_only`, or the equivalent of the tool).

## Registers

This IP has no software-visible registers.

## Programmer's Guide

This IP needs no software. Software sees each target at the addresses set by `TARGET_ID` and `TARGET_ADDR_WIDTH`.

## Design Verification

[sim/icn/tb_sbi_icn.vhd](sim/icn/tb_sbi_icn.vhd) tests `sbi_icn` with 2 masters (SBI BFM, or requests driven cycle by cycle) and 3 memory targets with a configurable number of wait states. A target not selected drives `ready = 1` and wrong data. Monitors check on every cycle that at most one master gets `ready` and at most one target is selected.

It runs with `"fix"`, `"or"` and an external default slave (`sim_soc_<name>`). Four other configurations run all the scenarios that apply: `sim_basic` (`"roundrobin"`, `"mux"`), `sim_addr32` (the same with 32-bit addresses), `sim_pipe` (the same with all the pipe stages) and `sim_one_hot`. `sim_pipeout_abort_next` has pipe stages on the target ports only.

| Scenario | Checks |
|----------|--------|
| `simple` | Each target written by a master and read by the other one; an access selects one target only |
| `default_slave` | Write and read of unmapped addresses, internal and external default slave |
| `exhaustive` | Every address of every target, written by a master and read by the other one |
| `arbitration` | Simultaneous requests: first granted master, `"fix"` and `"roundrobin"` |
| `contention` | Back-to-back accesses of both masters: order of the grants and data |
| `abort` | The granted master drops `cs` before `ready`: the other one gets the bus |
| `abort_next` | A read aborted at each of its cycles: the next access to the same target gets its own response |
| `latency` | Cycles from the request to `ready`, for each master, each target and the default slave |
| `clock_enable` | `cke_i = 0` before and after the grant holds the access |
| `reset` | A request held through a reset is served after it; a reset during an access cancels it |

[sim/cdc/tb_sbi_cdc.vhd](sim/cdc/tb_sbi_cdc.vhd) tests `sbi_cdc` between a master driven cycle by cycle and a memory with random wait states. Each scenario runs with three pairs of periods (`sim_cdc_<periods>_<name>`): `same`, `slow_target` and `fast_target`.

| Scenario | Checks |
|----------|--------|
| `access` | Random writes and reads, with pauses between them: each access seen once by the target, with its address and its data |
| `back_to_back` | `cs` kept at 1 between the accesses: one `ready` for each one |
| `latency` | Time from the request to `ready`, without wait state |
| `abort` | `cs` dropped at each cycle of an access: the next access gets its own response |
| `reset_s` | Reset of the master side at each cycle of an access: the target side sees a complete access, and the next ones are right |
| `reset_m` | Reset of the target side at each cycle of an access: the access is done after the reset |

Not simulated: metastability, `NB_MASTER` other than 2, targets with `TARGET_ADDR_WIDTH = 0` (both are only elaborated and synthesized), and pipe stages on the master ports only or on some of the target ports only. The testbench was checked by mutation testing: see [sim/README.md](sim/README.md). How to run the targets or a list of scenarios, and the CI: [verification flow](https://github.com/deuskane/asylum-project/blob/main/doc/verification.md).

## Dependencies and Related IPs

| Core | Repository | Purpose |
|------|------------|---------|
| `asylum:utils:pkg` (>= 1.10.0 for the testbench) | [asylum-utils-pkg](https://github.com/deuskane/asylum-utils-pkg) | `sbi_pkg`, `logic_pkg`, `convert_pkg`, `string_pkg` |
| `asylum:target:techmap` | [asylum-target-techmap](https://github.com/deuskane/asylum-target-techmap) | `sync2dffrn`, the synchronizer of `sbi_cdc` |
| `asylum:utils:ghdl_synth`, `asylum:utils:yosys_synth` | [asylum-utils-generators](https://github.com/deuskane/asylum-utils-generators) | Scripts of the lint and syn targets |
| `bitvis:verification:uvvm` | [UVVM](https://github.com/UVVM/UVVM) | Verification library, SBI BFM |

Used by [PicoSoC](https://github.com/deuskane/asylum-soc-picosoc), which also chains two interconnects through the external default slave. All the IPs: [asylum-project](https://github.com/deuskane/asylum-project).

## License

Apache License 2.0, see [LICENSE](LICENSE).
