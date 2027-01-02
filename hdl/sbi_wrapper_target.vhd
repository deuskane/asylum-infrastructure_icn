-------------------------------------------------------------------------------
-- Title      : sbi wrapper target
-- Project    : sbi (Pico Bus)
-------------------------------------------------------------------------------
-- File       : sbi_wrapper_target.vhd
-- Author     : Mathieu Rosière
-- Company    : 
-- Created    : 2014-06-03
-- Last update: 2027-01-01
-- Platform   : 
-- Standard   : VHDL'87
-------------------------------------------------------------------------------
-- Description: 
-------------------------------------------------------------------------------
-- Copyright (c) 2014 
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2014-06-03  1.0      mrosiere Created
-- 2025-08-03  1.1      mrosiere Use unconstrainted pbi
-- 2025-04-05  1.2      mrosiere Add Algo (binary/one-hot)
-- 2025-05-08  1.3      mrosiere CS depends of input cs Delete clock/reset port
-- 2027-01-01  1.4      mrosiere sel_o instead of cs_o : the response is selected by the address only
--                               (issue #16), in sbi_icn_mux_tgt (TGT_ZEROING deleted)
-- 2027-01-01  1.5      mrosiere ID as wide as the address of the bus
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;
library asylum;
use     asylum.sbi_pkg.all;
use     asylum.logic_pkg.all;
use     asylum.convert_pkg.all;

entity sbi_wrapper_target is
  -- =====[ Parameters ]==========================
  generic (
    NAME           : string  := "sbi_icn";
    SIZE_DATA      : natural := 8;
    SIZE_ADDR_IP   : natural := 0;
    ID             : std_logic_vector; -- Base address, (MSB downto 0), as wide as the address of the bus
    ADDR_ENCODING  : string  := "binary"  -- "binary" / "one_hot"
     );
  -- =====[ Interfaces ]==========================
  port (
    sel_o               : out   std_logic; -- Address of this target (cs not included)

    -- To IP
    sbi_ini_o           : out   sbi_ini_t;
    sbi_tgt_i           : in    sbi_tgt_t;
    
    -- From Bus
    sbi_ini_i           : in    sbi_ini_t;
    sbi_tgt_o           : out   sbi_tgt_t
    );
end sbi_wrapper_target;

architecture rtl of sbi_wrapper_target is
  constant SIZE_ADDR       : natural := sbi_ini_i.addr'length;
  constant SIZE_ADDR_ID    : natural := SIZE_ADDR-SIZE_ADDR_IP;
  constant IDX             : integer := onehot_to_integer(ID);
    
  signal   sbi_id          : std_logic_vector(SIZE_ADDR_ID-1 downto 0);
  signal   tgt_id          : std_logic_vector(SIZE_ADDR_ID-1 downto 0);
           
  signal   sel             : std_logic;
  signal   tgt_addr        : std_logic_vector(SIZE_ADDR_IP-1 downto 0);

  signal   ini_cs          : std_logic;
  signal   ini_re          : std_logic;
  signal   ini_we          : std_logic;
  signal   ini_addr        : std_logic_vector(sbi_ini_i.addr'range);
  signal   ini_wdata       : std_logic_vector(sbi_ini_i.wdata'range);

    
begin  -- rtl

  -----------------------------------------------------------------------------
  -- Check Parameters
  -----------------------------------------------------------------------------
--  assert SIZE_ADDR_IP>SBI_ADDR_WIDTH report "Invalid value at the parameter 'SIZE_ADDR_IP'" severity FAILURE;
  
  -----------------------------------------------------------------------------
  -- Target selection
  -----------------------------------------------------------------------------
  -- Don't use Alias to see this signal in gtkwave
  
  gen_addr_encoding_binary: if ADDR_ENCODING="binary"
  generate
    sbi_id             <= ini_addr(SIZE_ADDR   -1 downto SIZE_ADDR_IP);
    tgt_id             <= ID      (SIZE_ADDR   -1 downto SIZE_ADDR_IP);
    
    sel                <= '1' when (sbi_id = tgt_id) else
                          '0';
  end generate gen_addr_encoding_binary;
    
  gen_addr_encoding_one_hot: if ADDR_ENCODING="one_hot"
  generate
    sel                <= ini_addr(IDX);
  end generate gen_addr_encoding_one_hot;
  
  -----------------------------------------------------------------------------
  -- From Bus
  -----------------------------------------------------------------------------
  -- USe tmp signal to see this signal in gtkwave
  ini_cs             <= sbi_ini_i.cs   ;
  ini_re             <= sbi_ini_i.re   ;
  ini_we             <= sbi_ini_i.we   ;
  ini_addr           <= sbi_ini_i.addr ;
  ini_wdata          <= sbi_ini_i.wdata;

  tgt_addr           <= ini_addr(SIZE_ADDR_IP-1 downto 0);
  
  -----------------------------------------------------------------------------
  -- To Bus
  -----------------------------------------------------------------------------
  sbi_tgt_o          <= sbi_tgt_i;
  
  -----------------------------------------------------------------------------
  -- To IP
  -----------------------------------------------------------------------------
  sbi_ini_o.cs        <= ini_cs and sel;
  sbi_ini_o.re        <= ini_re;
  sbi_ini_o.we        <= ini_we;
  sbi_ini_o.addr      <= std_logic_vector(resize(unsigned(tgt_addr),sbi_ini_o.addr'length));
  sbi_ini_o.wdata     <= ini_wdata;

  sel_o               <= sel;
  
end rtl;
