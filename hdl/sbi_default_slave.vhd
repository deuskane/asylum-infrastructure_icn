-------------------------------------------------------------------------------
-- Title      : SBI Default Slave
-- Project    : 
-------------------------------------------------------------------------------
-- Description: Handle access to unmapped address space
-------------------------------------------------------------------------------
-- Copyright (c) 2025 
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2026/05/22  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;
library asylum;
use     asylum.sbi_pkg.all;

entity sbi_default_slave is
  generic (
    NAME         : string     := "sbi_icn"
  );
  port (
    clk_i               : in std_logic;
    cke_i               : in std_logic;
    arst_b_i            : in std_logic;

    sbi_ini_i           : in  sbi_ini_t;
    sbi_tgt_o           : out sbi_tgt_t
);
end entity sbi_default_slave;

architecture rtl of sbi_default_slave is
  signal ready_q : std_logic;
begin
  -- Default Slave is ready for any access and returns 0 data with an info name "Default" for debugging purposes
  sbi_tgt_o.ready     <= ready_q;
  sbi_tgt_o.rdata     <= (sbi_tgt_o.rdata'range => '0');
  sbi_tgt_o.info.name <= to_sbi_name(NAME & ".default_slave");

  p_ready : process (clk_i, arst_b_i) is
  begin
    if arst_b_i = '0' then
      ready_q <= '0';
    elsif rising_edge(clk_i) then
      if cke_i = '1' then
        ready_q <= sbi_ini_i.cs;
      end if;
    end if;
  end process p_ready;

-- pragma translate_off
  process (clk_i) is
  begin
    if rising_edge(clk_i) then
      -- Reset is not checked here because we want to see access attempts
      -- even if the system is being initialized (depending on needs)
      if cke_i = '1' and sbi_ini_i.cs = '1' then
        report "[" & NAME & "] SBI Interconnect: Access to Default Slave at address 0x" & to_hstring(sbi_ini_i.addr) severity note;
      end if;
    end if;
  end process;
-- pragma translate_on

end architecture rtl;