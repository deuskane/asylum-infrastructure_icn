-------------------------------------------------------------------------------
-- Title      : Interconnection
-- Project    : 
-------------------------------------------------------------------------------
-- Description: 
-------------------------------------------------------------------------------
-- Copyright (c) 2025 
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2025/03/22  1.0      mrosiere Created
-- 2025/04/08  1.1      mrosiere Add selection algo
-- 2025/05/08  1.2      mrosiere Change to into downto
-- 2026/05/22  1.3      mrosiere Add external default slave
-- 2027/01/01  1.4      mrosiere ready does not depend on cs : the response is selected by the address only (issue #16)
-- 2027/01/01  1.5      mrosiere Addresses of any width (TARGET_ID as wide as the address of the bus)
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;
library asylum;
use     asylum.logic_pkg.all;
use     asylum.sbi_pkg.all;
use     asylum.icn_pkg.all;
use     asylum.convert_pkg.all;

entity sbi_icn is
  
  generic (
    NAME                   : string     := "sbi_icn";
    NB_MASTER              : positive   := 1;       -- Number of Initiator Port
    MASTER_SEL             : string     := "fix";   -- "fix" / "roundrobin"
    NB_TARGET              : positive   := 1;       -- Number of Target Port
    TARGET_SEL             : string     := "or";    -- "or" / "mux"
    TARGET_ID              : sbi_addrs_t;           -- Base address of each target, as wide as the address of the bus
    TARGET_ADDR_WIDTH      : naturals_t ;
    TARGET_ADDR_ENCODING   : string     ;           -- "binary" / "one_hot"
    INTERNAL_DEFAULT_SLAVE : boolean    := True;    -- If True, a default slave is implemented internally.
                                                    -- If False, the default slave is implemented externally and connected to the last target port (NB_TARGET)
    PIPEOUT_ENABLE         : std_logic_vector(NB_TARGET-1 downto 0) := (others => '0'); -- Pipeline enable per target
    PIPEIN_ENABLE          : std_logic  := '0'       -- Pipeline enable for input

    );

  port (
    clk_i               : in std_logic;           -- Clock
    cke_i               : in std_logic;           -- Clock Enable
    arst_b_i            : in std_logic;           -- Asynchronous Reset Active Low

    -- From Bus
    sbi_inis_i          : in    sbi_inis_t (NB_MASTER-1 downto 0);
    sbi_tgts_o          : out   sbi_tgts_t (NB_MASTER-1 downto 0);
    
    sbi_inis_o          : out   sbi_inis_t (NB_TARGET-1 downto 0);
    sbi_tgts_i          : in    sbi_tgts_t (NB_TARGET-1 downto 0)
);
end entity sbi_icn;

architecture rtl of sbi_icn is

  -- Base addresses, each one (MSB downto 0) : a literal (x"80") is ascending
  function to_downto(v : sbi_addrs_t) return sbi_addrs_t is
    variable r : sbi_addrs_t(v'range)(v(v'low)'length-1 downto 0);
  begin
    for i in v'range loop
      r(i) := v(i);
    end loop;
    return r;
  end function to_downto;

  constant TGT_ID           : sbi_addrs_t(TARGET_ID'range)(TARGET_ID(TARGET_ID'low)'length-1 downto 0) := to_downto(TARGET_ID);

  -- Last address of a target : its base address, the local address bits at 1
  function last_addr(tgt : natural) return std_logic_vector is
    variable r : std_logic_vector(TGT_ID(tgt)'length-1 downto 0) := TGT_ID(tgt);
  begin
    r(TARGET_ADDR_WIDTH(tgt)-1 downto 0) := (others => '1');
    return r;
  end function last_addr;

  -- Constants
  constant NB_TARGET_INT    : positive   := NB_TARGET - (1-boolean'pos(INTERNAL_DEFAULT_SLAVE));

  -- Input Pipe
  signal   sbi_inis_pipein  : sbi_inis_t (NB_MASTER-1 downto 0)(addr (sbi_inis_i(0).addr'range), 
                                                                wdata(sbi_inis_i(0).wdata'range));
  signal   sbi_tgts_pipein  : sbi_tgts_t (NB_MASTER-1 downto 0)(rdata(SBI_DATA_WIDTH -1 downto 0));

  -- Master Selection
  signal   sbi_ini_mux      : sbi_ini_t(addr (sbi_inis_i(0).addr'range), 
                                        wdata(sbi_inis_i(0).wdata'range));
  signal   sbi_tgt_mux      : sbi_tgt_t(rdata(SBI_DATA_WIDTH -1 downto 0));

  -- Default Slave
  signal   sbi_ini_ds       : sbi_ini_t(addr (sbi_inis_i(0).addr'range), 
                                        wdata(sbi_inis_i(0).wdata'range));
  signal   sbi_tgt_ds       : sbi_tgt_t(rdata(SBI_DATA_WIDTH -1 downto 0));
  
  -- Target Selection
  signal   tgt_sel          : std_logic_vector(NB_TARGET-1 downto 0); -- Target addressed (cs not included)
  signal   any_sel          : std_logic;
  signal   sbi_tgts         : sbi_tgts_t (NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH -1 downto 0));

  -- Output Pipe 
  signal   sbi_inis_pipeout : sbi_inis_t (NB_TARGET-1 downto 0)(addr (sbi_inis_i(0).addr'range), 
                                                                wdata(sbi_inis_i(0).wdata'range));
  signal   sbi_tgts_pipeout : sbi_tgts_t (NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH -1 downto 0));

begin  -- architecture rtl

  -------------------------------------------------------------------------------
  -- Input pipelines per master
  -------------------------------------------------------------------------------
  gen_master_pipe: for m in 0 to NB_MASTER-1 generate
    ins_sbi_pipe_input : sbi_pipe
      generic map (
        NAME      => NAME,
        ENABLE    => PIPEIN_ENABLE = '1'
      )
      port map (
        clk_i     => clk_i,
        cke_i     => cke_i,
        arst_b_i  => arst_b_i,
        sbi_ini_i => sbi_inis_i(m),
        sbi_tgt_o => sbi_tgts_o(m),
        sbi_ini_o => sbi_inis_pipein(m),
        sbi_tgt_i => sbi_tgts_pipein(m)
      );
  end generate;

  -------------------------------------------------------------------------------
  -- Master Selection
  --
  -- Selection of the master initiator to be connected to the target side. Depending on
  -- the TARGET_SEL generic, the selection is done using an OR of the chip selects
  -------------------------------------------------------------------------------
  ins_sbi_icn_mux_mst : sbi_icn_mux_mst
    generic map (
      NAME         => NAME,
      NB_MASTER    => NB_MASTER,
      MASTER_SEL   => MASTER_SEL
    )
    port map (
      clk_i        => clk_i,
      cke_i        => cke_i,
      arst_b_i     => arst_b_i,
      sbi_inis_i   => sbi_inis_pipein,
      sbi_tgts_o   => sbi_tgts_pipein,
      sbi_ini_o    => sbi_ini_mux,
      sbi_tgt_i    => sbi_tgt_mux
    );

  --------------------------------------------------------------------------------
  -- Default slave
  --------------------------------------------------------------------------------
  -- Detection if at least one target is addressed
  -- Don't take into account the default slave if it is implemented internally
  any_sel       <= or tgt_sel(NB_TARGET_INT-1 downto 0);
  
  -- Signal preparation for the default slave
  process (ALL) is
  begin
    sbi_ini_ds    <= sbi_ini_mux;
    sbi_ini_ds.cs <= sbi_ini_mux.cs and not any_sel;
  end process;

  gen_internal_ds: if INTERNAL_DEFAULT_SLAVE 
  generate
  ins_sbi_default_slave : sbi_default_slave
    generic map (
      NAME           => NAME
    )
    port map (
      clk_i     => clk_i,
      cke_i     => cke_i,
      arst_b_i  => arst_b_i,
      sbi_ini_i => sbi_ini_ds,
      sbi_tgt_o => sbi_tgt_ds
    );
  end generate;
 
  gen_external_ds: if not INTERNAL_DEFAULT_SLAVE 
  generate
      -- Default slave is implemented externally and connected to the last target port (NB_TARGET)

      ins_sbi_wrapper_target : sbi_wrapper_target
      generic map(
        NAME           => NAME,
        SIZE_DATA      => SBI_DATA_WIDTH ,
        SIZE_ADDR_IP   => TARGET_ADDR_WIDTH(NB_TARGET-1),
        ID             => TGT_ID           (NB_TARGET-1),
        ADDR_ENCODING  => TARGET_ADDR_ENCODING
        )
      port map(
        sel_o          => open          ,
        sbi_ini_i      => sbi_ini_ds    ,
        sbi_tgt_o      => sbi_tgts  (NB_TARGET-1),
        sbi_ini_o      => sbi_inis_pipeout(NB_TARGET-1),
        sbi_tgt_i      => sbi_tgts_pipeout(NB_TARGET-1)
        );

        -- Its range is the whole address space: it is addressed when no other target is
        tgt_sel(NB_TARGET-1) <= not any_sel;

        sbi_tgt_ds <= sbi_tgt_null(sbi_tgt_ds);

  end generate;
 
  --------------------------------------------------------------------------------
  -- Target Mux
  -- Selects the target response to be sent back to the master side. 
  -- Depending on the TARGET_SEL generic, the selection is done using an OR of the chip selects or a mux.
  --------------------------------------------------------------------------------
  ins_sbi_icn_mux_tgt : sbi_icn_mux_tgt
    generic map (
      NAME         => NAME,
      NB_TARGET    => NB_TARGET,
      TARGET_SEL   => TARGET_SEL
    )
    port map (
      sbi_tgts_i   => sbi_tgts,
      sbi_tgt_ds_i => sbi_tgt_ds,
      tgt_sel_i    => tgt_sel,
      sbi_tgt_o    => sbi_tgt_mux
    );
  
  --------------------------------------------------------------------------------
  -- Target Wrappers
  -- Each target is wrapped with an address decoder
  --------------------------------------------------------------------------------
  gen_target: for tgt in 0 to NB_TARGET_INT-1
  generate
    
    ins_sbi_wrapper_target : sbi_wrapper_target
      generic map(
        NAME           => NAME,
        SIZE_DATA      => SBI_DATA_WIDTH ,
        SIZE_ADDR_IP   => TARGET_ADDR_WIDTH(tgt),
        ID             => TGT_ID           (tgt),
        ADDR_ENCODING  => TARGET_ADDR_ENCODING
        )
      port map(
        sel_o          => tgt_sel   (tgt),
        sbi_ini_i      => sbi_ini_mux    ,
        sbi_tgt_o      => sbi_tgts  (tgt),
        sbi_ini_o      => sbi_inis_pipeout(tgt),
        sbi_tgt_i      => sbi_tgts_pipeout(tgt)
        );
  end generate gen_target;

  -------------------------------------------------------------------------------
  -- Optional pipeline stage.
  --------------------------------------------------------------------------------
  gen_pipeout: for tgt in 0 to NB_TARGET-1
  generate
      ins_sbi_pipe_target : sbi_pipe
      generic map (
        NAME      => NAME,  
        ENABLE    => PIPEOUT_ENABLE(tgt) = '1'
      )
      port map (
        clk_i     => clk_i,
        cke_i     => cke_i,
        arst_b_i  => arst_b_i,
        sbi_ini_i => sbi_inis_pipeout(tgt),
        sbi_tgt_o => sbi_tgts_pipeout(tgt),
        sbi_ini_o => sbi_inis_o(tgt),
        sbi_tgt_i => sbi_tgts_i(tgt)
      );
  end generate gen_pipeout;

-- pragma translate_off
  process
  begin  -- process
    wait for 1 ps;

    -- Display general Interconnect configuration
    report "["&NAME&"] NB_MASTER                : " & integer'image(NB_MASTER) severity note;
    report "["&NAME&"]   * MASTER_SEL           : " & MASTER_SEL severity note;
    report "["&NAME&"] NB_TARGET                : " & integer'image(NB_TARGET) severity note;
    report "["&NAME&"]   * TARGET_SEL           : " & TARGET_SEL severity note;
    report "["&NAME&"]   * TARGET_ADDR_ENCODING : " & TARGET_ADDR_ENCODING severity note;
    report "["&NAME&"] INTERNAL_DEFAULT_SLAVE   : " & boolean'image(INTERNAL_DEFAULT_SLAVE) severity note;

    -- Check each target configuration and address range
    for tgt in 0 to NB_TARGET-1 loop
      report "["&NAME&"]["& sbi_tgts_i(tgt).info.name &"] Target["&to_hstring(TGT_ID(tgt))&" .. "&to_hstring(last_addr(tgt))&"] Address : "&integer'image(TARGET_ADDR_WIDTH(tgt)) severity note;

      -- Ensure only one bit is set for one-hot encoding
      if (TARGET_ADDR_ENCODING = "one_hot")
      then
        report "  * Index : " &integer'image(onehot_to_integer(TGT_ID(tgt))) severity note;
        if (count_ones(TGT_ID(tgt)) /= 1)
        then
           report "["&NAME&"]["& sbi_tgts_i(tgt).info.name &"] Error: Target " & integer'image(tgt) & " ID must be one-hot encoded" severity failure;
        end if;

        -- Ensure the local address bits of the target don't include the select bit
        -- of any target (itself included): else an access to this target also selects
        -- the other one, or a part of its own address space is unreachable
        for tgt2 in 0 to NB_TARGET_INT-1
        loop
          if (count_ones(TGT_ID(tgt2)) = 1) and
             (TARGET_ADDR_WIDTH(tgt) > onehot_to_integer(TGT_ID(tgt2)))
          then
             report "["&NAME&"] Error: One-hot overlap: Target " & integer'image(tgt) & " (" & sbi_tgts_i(tgt).info.name & ") local address width " & integer'image(TARGET_ADDR_WIDTH(tgt)) &
                    " includes the select bit " & integer'image(onehot_to_integer(TGT_ID(tgt2))) &
                    " of Target " & integer'image(tgt2) & " (" & sbi_tgts_i(tgt2).info.name & ")"
                    severity failure;
          end if;
        end loop;
      end if;

      -- Ensure the base address is aligned with the address width
      -- (a target with a 0-bit address width has nothing to check: the numeric_std
      --  comparison of the null slice with 0 returns TRUE)
      if (TARGET_ADDR_ENCODING = "binary")
      then
        if (TARGET_ADDR_WIDTH(tgt) > 0) and
           (unsigned(TGT_ID(tgt)(TARGET_ADDR_WIDTH(tgt)-1 downto 0)) /= 0)
        then
           report "["&NAME&"]["& sbi_tgts_i(tgt).info.name &"] Error: Target " & integer'image(tgt) & " ID must have the lower " & integer'image(TARGET_ADDR_WIDTH(tgt)) & " bits set to 0" severity failure;
        end if;
      end if;

      -- Specific checks for External Default Slave configuration
      if not INTERNAL_DEFAULT_SLAVE and tgt = NB_TARGET-1 then
        if unsigned(TGT_ID(tgt)) /= 0 then
           report "["&NAME&"]["& sbi_tgts_i(tgt).info.name &"] Error: External Default Slave (last target) must have ID=0" severity failure;
        end if;
        if TARGET_ADDR_WIDTH(tgt) /= sbi_inis_i(0).addr'length then
           report "["&NAME&"]["& sbi_tgts_i(tgt).info.name &"] Error: External Default Slave (last target) must have ADDR_WIDTH=" & integer'image(sbi_inis_i(0).addr'length) severity failure;
        end if;
      end if;

      -- Check for overlapping address ranges between targets
      for tgt2 in tgt+1 to NB_TARGET_INT-1 
      loop
        if (unsigned(TGT_ID(tgt))  <= unsigned(last_addr(tgt2))) and
           (unsigned(TGT_ID(tgt2)) <= unsigned(last_addr(tgt)))
        then
           report "["&NAME&"] Error: Overlap detected between:" &
                  " Target " & integer'image(tgt)  & " (" & sbi_tgts_i(tgt).info.name  & ") [" & to_hstring(TGT_ID(tgt))  & " .. " & to_hstring(last_addr(tgt)) & "]" &
                  " and " &
                  " Target " & integer'image(tgt2) & " (" & sbi_tgts_i(tgt2).info.name & ") [" & to_hstring(TGT_ID(tgt2)) & " .. " & to_hstring(last_addr(tgt2)) & "]"
                  severity failure;
        end if;
      end loop;

    end loop;

    wait;
  end process;
-- pragma translate_on  

end architecture rtl;
