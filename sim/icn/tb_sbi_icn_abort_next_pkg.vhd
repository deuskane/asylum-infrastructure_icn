-------------------------------------------------------------------------------
-- Title      : tb_sbi_icn_abort_next_pkg
-- Project    : Asylum
-------------------------------------------------------------------------------
-- File       : tb_sbi_icn_abort_next_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Scenario abort_next of tb_sbi_icn, from reset :
--              Master 0 releases cs before the ready of a slow target
--              (protocol violation), then the same target gets the next
--              access, of master 1 or of master 0 : it must get its own
--              response, not the one of the aborted read, and a write must
--              not be lost. The abort is done at every cycle from the
--              request to the cycle before ready : in every state of the
--              sbi_pipe stages of the path. Needs a memory target with wait
--              states : test_applies.
-------------------------------------------------------------------------------
-- Copyright (c) 2026
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2026-12-16  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library work;
use     work.tb_sbi_icn_bfm_pkg.all;

package tb_sbi_icn_abort_next_pkg is

  -- Master 0 aborts a read of a slow target, at every cycle before ready,
  -- then master 1 or master 0 reads or writes the same target
  procedure run
    (constant cfg      : in    t_tb_cfg
    ;signal   clk      : in    std_logic
    ;signal   sbi_ifs  : inout t_sbi_if_array
    );

end package tb_sbi_icn_abort_next_pkg;

package body tb_sbi_icn_abort_next_pkg is

  procedure run
    (constant cfg      : in    t_tb_cfg
    ;signal   clk      : in    std_logic
    ;signal   sbi_ifs  : inout t_sbi_if_array
    ) is
    variable v_tgt  : natural := 0;
    variable v_last : natural;
    variable v_acc  : t_access;
    variable v_done : boolean;
    variable v_data : natural := 16#80#;
  begin
    -- Slowest memory target
    for t in 0 to C_NB_MEM-1 loop
      if cfg.wait_states(t) > cfg.wait_states(v_tgt)
      then
        v_tgt := t;
      end if;
    end loop;

    wr(0, taddr(cfg, v_tgt, 1), x"11", "data of the aborted read", clk, sbi_ifs);
    wr(0, taddr(cfg, v_tgt, 2), x"55", "data of the next read"   , clk, sbi_ifs);

    -- Last rising edge before the abort : 2 before the one with ready
    v_last := work.tb_sbi_icn_latency_pkg.latency(cfg, v_tgt) - 2;

    for d in 1 to v_last loop
      for m in C_NB_MASTER-1 downto 0 loop
        for we in 0 to 1 loop
          -- Master 0 : read aborted after d rising edges
          wait until falling_edge(clk);
          drive(0, rd_acc(cfg, v_tgt, 1, 16#11#), sbi_ifs);
          cycles(d, clk);
          wait until falling_edge(clk);
          idle(0, sbi_ifs);

          -- Next access : master 1 at once, master 0 after one idle cycle
          if m = 0
          then
            wait until falling_edge(clk);
          end if;
          if we = 1
          then
            v_data := v_data + 1;
            v_acc  := wr_acc(cfg, v_tgt, 3, v_data);
          else
            v_acc  := rd_acc(cfg, v_tgt, 2, 16#55#);
          end if;
          drive(m, v_acc, sbi_ifs);

          v_done := false;
          for i in 1 to C_TIMEOUT loop
            wait until rising_edge(clk);
            if sbi_ifs(m).ready = '1'
            then
              v_done := true;
              exit;
            end if;
          end loop;
          chk_true(v_done, "abort after " & integer'image(d) & " cycles : M" & integer'image(m) & " gets ready");
          if we = 0
          then
            check_value(sbi_ifs(m).rdata, v_acc.data, error, "abort after " & integer'image(d) & " cycles : M" & integer'image(m) & " reads its own data", C_TB_SCOPE);
          end if;
          wait until falling_edge(clk);
          idle(m, sbi_ifs);

          if we = 1
          then
            chk(m, v_acc.addr, v_acc.data, "abort after " & integer'image(d) & " cycles : read back the next write", clk, sbi_ifs);
          end if;
        end loop;
      end loop;
    end loop;
  end procedure;

end package body tb_sbi_icn_abort_next_pkg;
