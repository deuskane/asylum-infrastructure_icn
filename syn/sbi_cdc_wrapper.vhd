-------------------------------------------------------------------------------
-- Title      : sbi_cdc_wrapper
-- Project    : Asylum
-------------------------------------------------------------------------------
-- File       : sbi_cdc_wrapper.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: sbi_cdc with flat and constrained ports, for the lint and syn
--              targets (sbi_cdc has unconstrained SBI record ports)
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-02  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library asylum;
use     asylum.sbi_pkg.all;

entity sbi_cdc_wrapper is
  generic (
    ADDR_WIDTH    : positive := 8
  );
  port (
    -- Initiator side
    s_clk_i       : in  std_logic;
    s_arst_b_i    : in  std_logic;
    s_cs_i        : in  std_logic;
    s_re_i        : in  std_logic;
    s_we_i        : in  std_logic;
    s_addr_i      : in  std_logic_vector(ADDR_WIDTH    -1 downto 0);
    s_wdata_i     : in  std_logic_vector(SBI_DATA_WIDTH-1 downto 0);
    s_ready_o     : out std_logic;
    s_rdata_o     : out std_logic_vector(SBI_DATA_WIDTH-1 downto 0);

    -- Target side
    m_clk_i       : in  std_logic;
    m_arst_b_i    : in  std_logic;
    m_cs_o        : out std_logic;
    m_re_o        : out std_logic;
    m_we_o        : out std_logic;
    m_addr_o      : out std_logic_vector(ADDR_WIDTH    -1 downto 0);
    m_wdata_o     : out std_logic_vector(SBI_DATA_WIDTH-1 downto 0);
    m_ready_i     : in  std_logic;
    m_rdata_i     : in  std_logic_vector(SBI_DATA_WIDTH-1 downto 0)
  );
end entity sbi_cdc_wrapper;

architecture rtl of sbi_cdc_wrapper is

  signal s_ini    : sbi_ini_t(addr (ADDR_WIDTH    -1 downto 0),
                              wdata(SBI_DATA_WIDTH-1 downto 0));
  signal s_tgt    : sbi_tgt_t(rdata(SBI_DATA_WIDTH-1 downto 0));
  signal m_ini    : sbi_ini_t(addr (ADDR_WIDTH    -1 downto 0),
                              wdata(SBI_DATA_WIDTH-1 downto 0));
  signal m_tgt    : sbi_tgt_t(rdata(SBI_DATA_WIDTH-1 downto 0));

begin

  s_ini.cs        <= s_cs_i;
  s_ini.re        <= s_re_i;
  s_ini.we        <= s_we_i;
  s_ini.addr      <= s_addr_i;
  s_ini.wdata     <= s_wdata_i;
  s_ready_o       <= s_tgt.ready;
  s_rdata_o       <= s_tgt.rdata;

  m_cs_o          <= m_ini.cs;
  m_re_o          <= m_ini.re;
  m_we_o          <= m_ini.we;
  m_addr_o        <= m_ini.addr;
  m_wdata_o       <= m_ini.wdata;
  m_tgt.ready     <= m_ready_i;
  m_tgt.rdata     <= m_rdata_i;
  m_tgt.info.name <= to_sbi_name("target");

  ins_sbi_cdc : entity asylum.sbi_cdc
    port map (
      s_clk_i     => s_clk_i,
      s_arst_b_i  => s_arst_b_i,
      s_sbi_ini_i => s_ini,
      s_sbi_tgt_o => s_tgt,
      m_clk_i     => m_clk_i,
      m_arst_b_i  => m_arst_b_i,
      m_sbi_ini_o => m_ini,
      m_sbi_tgt_i => m_tgt
    );

end architecture rtl;
