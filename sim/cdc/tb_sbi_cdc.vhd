-------------------------------------------------------------------------------
-- Title      : Testbench of sbi_cdc
-- Project    : Asylum
-------------------------------------------------------------------------------
-- File       : tb_sbi_cdc.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: One scenario per run (TEST), for a pair of clock periods.
--              The target is a memory with random wait states. Outside an
--              access it drives a random ready and wrong data.
--              On every cycle of m_clk : a request does not change before its
--              ready. In every scenario : each access reads its own data.
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-02  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;
use     ieee.math_real.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.icn_pkg.all;
use     asylum.techmap_pkg.all;

entity tb_sbi_cdc is
  generic
  (TEST                : string   := "access"
  ;S_PERIOD            : positive := 10 -- in ns
  ;M_PERIOD            : positive := 10 -- in ns
  );
end entity tb_sbi_cdc;

architecture sim of tb_sbi_cdc is

  constant C_TB_SCOPE  : string   := "TB_SBI_CDC";
  constant C_S_PERIOD  : time     := S_PERIOD * 1 ns;
  constant C_M_PERIOD  : time     := M_PERIOD * 1 ns;
  constant C_M_PHASE   : time     := 3 ns;
  constant C_RESET     : time     := 5 * maximum(C_S_PERIOD, C_M_PERIOD);
  constant C_MAX_WAIT  : natural  := 3; -- Wait states of the target
  constant C_TIMEOUT   : time     := 20 * (C_S_PERIOD + C_M_PERIOD) + 2*C_RESET;

  subtype  byte_t      is std_logic_vector( 8-1 downto 0);
  subtype  addr_t      is std_logic_vector(32-1 downto 0);
  type     mem_t       is array (0 to 255) of byte_t;

  signal   s_clk       : std_logic := '0';
  signal   m_clk       : std_logic := '0';
  signal   s_arst_b    : std_logic := '0';
  signal   m_arst_b    : std_logic := '0';

  signal   s_ini       : sbi_ini_t(addr (addr_t'range), wdata(byte_t'range)) :=
    (cs => '0', re => '0', we => '0', addr => (addr_t'range => '0'), wdata => (byte_t'range => '0'));
  signal   s_tgt       : sbi_tgt_t(rdata(byte_t'range));
  signal   m_ini       : sbi_ini_t(addr (addr_t'range), wdata(byte_t'range));
  signal   m_tgt       : sbi_tgt_t(rdata(byte_t'range));

  -- Target
  signal   mem         : mem_t;
  signal   no_wait     : boolean   := false;
  signal   m_ready     : std_logic := '0';
  signal   nb_access   : natural   := 0;
  signal   last_addr   : addr_t;
  signal   it_r        : std_logic := '0'; -- Register of m_clk : bit 0 of the last write
  signal   it_s        : std_logic;        -- it_r on s_clk

  function init(i : natural) return byte_t is
  begin
    return std_logic_vector(to_unsigned((16#5A# + 29*i) mod 256, 8));
  end function init;

begin

  s_clk <= not s_clk after C_S_PERIOD/2;

  p_m_clk : process
  begin
    wait for C_M_PHASE;
    loop
      m_clk <= '1';
      wait for C_M_PERIOD/2;
      m_clk <= '0';
      wait for C_M_PERIOD - C_M_PERIOD/2;
    end loop;
  end process p_m_clk;

  dut : sbi_cdc
    generic map
    (NAME         => "CDC"
    )
    port map
    (s_clk_i      => s_clk
    ,s_arst_b_i   => s_arst_b
    ,s_sbi_ini_i  => s_ini
    ,s_sbi_tgt_o  => s_tgt
    ,m_clk_i      => m_clk
    ,m_arst_b_i   => m_arst_b
    ,m_sbi_ini_o  => m_ini
    ,m_sbi_tgt_i  => m_tgt
    );

  -----------------------------------------------------------------------------
  -- Target
  -----------------------------------------------------------------------------
  p_target : process (m_clk)
    variable seed1     : positive := 11;
    variable seed2     : positive := 23;
    variable rnd       : real;
    variable wait_left : integer  := 0;
    variable first     : boolean  := true;
    variable index     : natural;
  begin
    if rising_edge(m_clk)
    then
      if first
      then
        for i in mem'range loop
          mem(i) <= init(i);
        end loop;
        first := false;
      end if;

      if m_ini.cs = '1' and m_ready = '1'
      then
        index     := to_integer(unsigned(m_ini.addr(7 downto 0)));
        nb_access <= nb_access + 1;
        last_addr <= m_ini.addr;
        check_value(m_ini.we xor m_ini.re, '1', error, "target : a read or a write", C_TB_SCOPE, ID_NEVER);
        if m_ini.we = '1'
        then
          mem(index) <= m_ini.wdata;
        end if;
      end if;

      -- ready of the next cycle : random outside an access, then wait states
      uniform(seed1, seed2, rnd);
      if m_ini.cs = '1' and m_ready = '0'
      then
        wait_left := wait_left - 1;
        m_ready   <= '1' when wait_left <= 0 else '0';
      else
        wait_left := integer(floor(rnd * real(C_MAX_WAIT+1)));
        m_ready   <= '1' when wait_left = 0 or no_wait else '0';
      end if;
    end if;
  end process p_target;

  m_tgt.ready     <= m_ready;
  m_tgt.rdata     <= mem(to_integer(unsigned(m_ini.addr(7 downto 0)))) when m_ini.cs = '1' and m_ready = '1' else x"EE";
  m_tgt.info.name <= to_sbi_name("target");

  -- A register fed by the target, as an interrupt, and its synchronizer
  p_it : process (m_clk)
    variable value : std_logic := '0';
  begin
    if rising_edge(m_clk)
    then
      it_r <= value;
      if m_ini.cs = '1' and m_ready = '1' and m_ini.we = '1'
      then
        value := m_ini.wdata(0);
      end if;
    end if;
  end process p_it;

  ins_it_sync : sync2dffrn
    port map (clk_i => s_clk, arst_b_i => '1', d_i => it_r, q_o => it_s);

  -----------------------------------------------------------------------------
  -- The request does not change until ready, whatever happens on the s side
  -----------------------------------------------------------------------------
  p_monitor : process (m_clk, m_arst_b)
    variable pending   : boolean := false;
    variable addr      : addr_t;
    variable wdata     : byte_t;
    variable we        : std_logic;
  begin
    if m_arst_b = '0'
    then
      pending := false;
    elsif rising_edge(m_clk)
    then
      if pending
      then
        check_value(m_ini.cs   , '1'  , error, "target : cs until ready"   , C_TB_SCOPE, ID_NEVER);
        check_value(m_ini.we   , we   , error, "target : we until ready"   , C_TB_SCOPE, ID_NEVER);
        check_value(m_ini.addr , addr , error, "target : addr until ready" , C_TB_SCOPE, HEX, KEEP_LEADING_0, ID_NEVER);
        check_value(m_ini.wdata, wdata, error, "target : wdata until ready", C_TB_SCOPE, HEX, KEEP_LEADING_0, ID_NEVER);
      end if;
      pending := m_ini.cs = '1' and m_ready = '0';
      addr    := m_ini.addr;
      wdata   := m_ini.wdata;
      we      := m_ini.we;
    end if;
  end process p_monitor;

  -----------------------------------------------------------------------------
  -- Initiator
  -----------------------------------------------------------------------------
  p_sequencer : process
    variable seed1     : positive := 3;
    variable seed2     : positive := 5;
    variable model     : mem_t;
    variable nb        : natural;
    variable start     : time;

    impure function random(max : natural) return natural is -- 0 to max
      variable rnd     : real;
    begin
      uniform(seed1, seed2, rnd);
      return integer(floor(rnd * real(max+1)));
    end function random;

    procedure cycles(constant n : in natural) is
    begin
      for i in 1 to n loop
        wait until rising_edge(s_clk);
      end loop;
    end procedure cycles;

    procedure request(constant we : in std_logic; constant addr : in addr_t; constant data : in byte_t) is
    begin
      s_ini <= (cs => '1', re => not we, we => we, addr => addr, wdata => data);
    end procedure request;

    -- Outside an access : wrong request
    procedure no_request is
    begin
      s_ini <= (cs => '0', re => '1', we => '1', addr => x"BADBAD00", wdata => x"BD");
    end procedure no_request;

    -- Until the edge with ready
    procedure response(constant msg : in string) is
      constant limit   : time := now + C_TIMEOUT;
    begin
      loop
        wait until rising_edge(s_clk);
        exit when s_tgt.ready = '1' or now > limit;
      end loop;
      check_value(s_tgt.ready, '1', failure, msg & " : ready", C_TB_SCOPE, ID_NEVER);
    end procedure response;

    procedure wr(constant addr : in addr_t; constant data : in byte_t; constant msg : in string) is
    begin
      request ('1', addr, data);
      response(msg);
      no_request;
      model(to_integer(unsigned(addr(7 downto 0)))) := data;
    end procedure wr;

    procedure rd(constant addr : in addr_t; constant msg : in string) is
    begin
      request ('0', addr, x"00");
      response(msg);
      check_value(s_tgt.rdata, model(to_integer(unsigned(addr(7 downto 0)))), error, msg, C_TB_SCOPE);
      no_request;
    end procedure rd;

    impure function random_addr return addr_t is
    begin
      return std_logic_vector(to_unsigned(random(2**16-1), 16)) & std_logic_vector(to_unsigned(random(2**16-1), 16));
    end function random_addr;

    ---------------------------------------------------------------------------
    -- access : random accesses, each one seen once by the target
    ---------------------------------------------------------------------------
    procedure test_access is
      variable addr    : addr_t;
      variable data    : byte_t;
    begin
      for i in 1 to 200 loop
        addr := random_addr;
        data := std_logic_vector(to_unsigned(random(255), 8));
        nb   := nb_access;
        if random(1) = 1
        then
          wr(addr, data, "write " & to_string(i));
          check_value(it_s, data(0), error, "register fed by the target up to date", C_TB_SCOPE, ID_NEVER);
        else
          rd(addr, "read " & to_string(i));
        end if;
        check_value(nb_access, nb+1, error, "one access of the target", C_TB_SCOPE, ID_NEVER);
        check_value(last_addr, addr, error, "address of the target"   , C_TB_SCOPE, HEX, KEEP_LEADING_0, ID_NEVER);
        for c in 1 to random(4) loop
          cycles(1);
          check_value(s_tgt.ready, '0', error, "no ready without access", C_TB_SCOPE, ID_NEVER);
        end loop;
      end loop;
      for i in 0 to 255 loop
        rd(std_logic_vector(to_unsigned(i, 32)), "content of the target");
      end loop;
    end procedure test_access;

    ---------------------------------------------------------------------------
    -- back_to_back : cs stays at 1 between the accesses
    ---------------------------------------------------------------------------
    procedure test_back_to_back is
      variable addr    : addr_t;
      variable data    : byte_t;
    begin
      nb := nb_access;
      for i in 0 to 63 loop
        addr := std_logic_vector(to_unsigned(3*(i/2), 32));
        data := std_logic_vector(to_unsigned(7*i+1, 8));
        if i mod 2 = 0
        then
          request ('1', addr, data);
          response("write " & to_string(i));
          model(3*(i/2)) := data;
        else
          request ('0', addr, x"00");
          response("read "  & to_string(i));
          check_value(s_tgt.rdata, model(3*(i/2)), error, "read " & to_string(i), C_TB_SCOPE);
        end if;
      end loop;
      no_request;
      check_value(nb_access, nb+64, error, "one access of the target per access", C_TB_SCOPE);
    end procedure test_back_to_back;

    ---------------------------------------------------------------------------
    -- latency : target without wait state
    ---------------------------------------------------------------------------
    procedure test_latency is
      variable latency : time;
      variable min     : time := 1 ms;
      variable max     : time := 0 ns;
    begin
      no_wait <= true;
      for i in 0 to 63 loop
        wait for 5*(C_S_PERIOD + C_M_PERIOD);
        cycles(1 + random(3));
        start   := now;
        rd(std_logic_vector(to_unsigned(i, 32)), "read " & to_string(i));
        latency := now - start;
        min     := minimum(min, latency);
        max     := maximum(max, latency);
      end loop;
      log(ID_SEQUENCER, "From the request to ready : " & to_string(min) & " to " & to_string(max), C_TB_SCOPE);
      check_value(min >= 4*C_S_PERIOD + 4*C_M_PERIOD, error, "shortest access, 4 cycles of each clock", C_TB_SCOPE);
      check_value(max <= 5*C_S_PERIOD + 5*C_M_PERIOD, error, "longest access, 5 cycles of each clock", C_TB_SCOPE);
    end procedure test_latency;

    ---------------------------------------------------------------------------
    -- abort : cs released before ready, after every number of cycles
    ---------------------------------------------------------------------------
    procedure test_abort is
    begin
      for w in boolean loop
        no_wait <= w; -- true : the same duration for every access
        for d in 1 to 8*(C_S_PERIOD + C_M_PERIOD)/C_S_PERIOD loop
          for gap in 1 to 3 loop
            request('0', x"00000010", x"00");
            for c in 1 to d loop
              cycles(1);
              exit when s_tgt.ready = '1';
            end loop;
            no_request;
            cycles(gap);
            rd(x"00000020", "read after an abort after " & to_string(d) & " cycles");
            wr(x"00000030", std_logic_vector(to_unsigned(4*d+gap, 8)), "write after an abort");
            rd(x"00000030", "read back");
          end loop;
        end loop;
      end loop;
    end procedure test_abort;

    ---------------------------------------------------------------------------
    -- reset_s : the initiator side is reset during an access
    ---------------------------------------------------------------------------
    procedure test_reset_s is
    begin
      for d in 0 to 10*(C_S_PERIOD + C_M_PERIOD)/C_S_PERIOD loop
        nb       := nb_access;
        request('0', x"12345610", x"00");
        for c in 1 to d loop
          cycles(1);
          if s_tgt.ready = '1'
          then
            no_request;
          end if;
        end loop;
        wait for C_S_PERIOD/3;
        s_arst_b <= '0';
        no_request;
        wait for C_S_PERIOD/10;
        check_value(s_tgt.ready, '0', error, "no ready in reset", C_TB_SCOPE, ID_NEVER);
        wait for C_RESET;
        s_arst_b <= '1';
        cycles(1);
        rd(x"87654320", "read after a reset after " & to_string(d) & " cycles");
        check_value_in_range(nb_access - nb, 1, 2, error, "accesses of the target", C_TB_SCOPE);
        wr(x"00000030", std_logic_vector(to_unsigned(d+1, 8)), "write after a reset");
        rd(x"00000030", "read back");
      end loop;
    end procedure test_reset_s;

    ---------------------------------------------------------------------------
    -- reset_m : the target side is reset during an access
    ---------------------------------------------------------------------------
    procedure test_reset_m is
      variable data    : byte_t;
    begin
      for d in 0 to 10*(C_S_PERIOD + C_M_PERIOD)/C_M_PERIOD loop
        data     := std_logic_vector(to_unsigned(3*d+1, 8));
        request('1', x"00000040", data);
        wait for d*C_M_PERIOD + C_M_PERIOD/3;
        m_arst_b <= '0';
        wait for C_M_PERIOD/10;
        check_value(m_ini.cs, '0', error, "target : no access in reset", C_TB_SCOPE, ID_NEVER);
        m_arst_b <= '1' after C_RESET;
        response("write during a reset after " & to_string(d) & " cycles");
        no_request;
        model(16#40#) := data;
        if m_arst_b = '0'
        then
          wait until m_arst_b = '1';
        end if;
        cycles(1);
        rd(x"00000040", "read back after the reset");
        rd(x"00000020", "another read");
      end loop;
    end procedure test_reset_m;

  begin
    log(ID_LOG_HDR, "TEST " & TEST & ", s_clk " & to_string(C_S_PERIOD) & ", m_clk " & to_string(C_M_PERIOD), C_TB_SCOPE);
    for i in model'range loop
      model(i) := init(i);
    end loop;
    no_request;
    wait for C_RESET;
    s_arst_b <= '1';
    wait for C_M_PERIOD;
    m_arst_b <= '1';
    cycles(1);

    if    TEST = "access"       then test_access;
    elsif TEST = "back_to_back" then test_back_to_back;
    elsif TEST = "latency"      then test_latency;
    elsif TEST = "abort"        then test_abort;
    elsif TEST = "reset_s"      then test_reset_s;
    elsif TEST = "reset_m"      then test_reset_m;
    else  alert(TB_FAILURE, "Unknown test " & TEST & " (access, back_to_back, latency, abort, reset_s, reset_m)", C_TB_SCOPE);
    end if;

    wait for C_TIMEOUT;
    report_alert_counters(FINAL);
    std.env.stop;
    wait;
  end process p_sequencer;

end architecture sim;
