-------------------------------------------------------------------------------
-- Title      : SBI Interconnect Mux
-- Project    : 
-------------------------------------------------------------------------------
-- Description: Multiplexing of SBI target responses
-------------------------------------------------------------------------------
-- Copyright (c) 2026
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2026/05/22  1.0      mrosiere Created
-- 2027/01/01  1.1      mrosiere Selection by the address only : ready does not depend on cs
--                               (issue #16) ; "or" : responses not selected forced to 0 here
-------------------------------------------------------------------------------
library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;
library asylum;
use     asylum.sbi_pkg.all;

entity sbi_icn_mux_tgt is
  generic (
    NAME         : string   := "sbi_icn";
    NB_TARGET    : positive := 1;
    TARGET_SEL   : string   := "or"
  );
  port (
    sbi_tgts_i   : in  sbi_tgts_t(NB_TARGET-1 downto 0);
    sbi_tgt_ds_i : in  sbi_tgt_t;
    tgt_sel_i    : in  std_logic_vector(NB_TARGET-1 downto 0); -- Target addressed (cs not included)
    sbi_tgt_o    : out sbi_tgt_t
  );
end entity sbi_icn_mux_tgt;

architecture rtl of sbi_icn_mux_tgt is
begin

  gen_algo_sel_or: if TARGET_SEL = "or" generate
    process (sbi_tgts_i, tgt_sel_i, sbi_tgt_ds_i) is
      variable v_sbi_tgt : sbi_tgt_t(rdata(sbi_tgt_o.rdata'range));
    begin
      -- Réponse de l'esclave par défaut si aucune cible n'est adressée
      v_sbi_tgt.ready := sbi_tgt_ds_i.ready and not (or tgt_sel_i);
      v_sbi_tgt.rdata := sbi_tgt_ds_i.rdata and not (or tgt_sel_i);
      for tgt in 0 to NB_TARGET-1 loop
        v_sbi_tgt.ready := v_sbi_tgt.ready or (sbi_tgts_i(tgt).ready and tgt_sel_i(tgt));
        v_sbi_tgt.rdata := v_sbi_tgt.rdata or (sbi_tgts_i(tgt).rdata and tgt_sel_i(tgt));
      end loop;
      v_sbi_tgt.info.name := to_sbi_name(NAME);
      sbi_tgt_o <= v_sbi_tgt;
    end process;
  end generate gen_algo_sel_or;

  gen_algo_sel_mux: if TARGET_SEL = "mux" generate
    process (sbi_tgts_i, tgt_sel_i, sbi_tgt_ds_i) is
      variable v_sbi_tgt : sbi_tgt_t(rdata(sbi_tgt_o.rdata'range));
    begin
      -- Par défaut, prendre la réponse de l'esclave par défaut
      v_sbi_tgt := sbi_tgt_ds_i;
      for tgt in 0 to NB_TARGET-1 loop
        if tgt_sel_i(tgt) = '1' then
          v_sbi_tgt := sbi_tgts_i(tgt);
        end if;
      end loop;
      v_sbi_tgt.info.name := to_sbi_name(NAME);
      sbi_tgt_o <= v_sbi_tgt;
    end process;
  end generate gen_algo_sel_mux;

end architecture rtl;