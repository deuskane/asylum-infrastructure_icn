-------------------------------------------------------------------------------
-- Title      : sbi_cdc
-- Project    : Asylum
-------------------------------------------------------------------------------
-- File       : sbi_cdc.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: SBI link between two clocks without any relation : the
--              initiator is on s_clk_i, the target on m_clk_i. One access at a
--              time.
--                s side                              m side
--                request stored, req = 1       --->
--                                              <---  idle = 0, access
--                                              <---  done = 1, rdata stored
--                ready = 1, req = 0            --->
--                                              <---  done = 0, idle = 1
--              * Only req, idle and done are synchronized (sync2dffrn). The
--                request and rdata are registers that do not change while the
--                other side uses them : no synchronizer, but their delay must
--                stay below 2 cycles of the clock that reads them.
--              * Each side has its own reset, and one side can be reset alone :
--                - s side : the target still sees a complete access. idle tells
--                  when it is over : no new request before
--                - m side : the access waits for the end of the reset, then
--                  starts again from its beginning
--                A reset lasts at least 5 cycles of the slowest clock.
--              * done is set one cycle after the ready of the target : a
--                register fed by the target (an interrupt) is up to date when
--                the initiator gets ready.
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
use     asylum.techmap_pkg.all;

entity sbi_cdc is
  generic
  (NAME                : string := "sbi_cdc"
  );
  port
  (-- Initiator side
   s_clk_i             : in  std_logic
  ;s_arst_b_i          : in  std_logic -- asynchronous reset
  ;s_sbi_ini_i         : in  sbi_ini_t
  ;s_sbi_tgt_o         : out sbi_tgt_t

   -- Target side
  ;m_clk_i             : in  std_logic
  ;m_arst_b_i          : in  std_logic -- asynchronous reset
  ;m_sbi_ini_o         : out sbi_ini_t
  ;m_sbi_tgt_i         : in  sbi_tgt_t
  );
end entity sbi_cdc;

architecture rtl of sbi_cdc is

  -- s side
  signal   start       : std_logic;
  signal   req_r       : std_logic; -- to m
  signal   ready_r     : std_logic;
  signal   abort_r     : std_logic; -- The initiator has released cs before ready
  signal   request_r   : sbi_ini_t(addr (s_sbi_ini_i.addr 'range),
                                   wdata(s_sbi_ini_i.wdata'range));
  signal   idle_s      : std_logic; -- idle_r on s_clk_i
  signal   done_s      : std_logic; -- done_r on s_clk_i

  -- m side
  type     state_t is (IDLE, ACCESSING, DONE);
  signal   state_r     : state_t;
  signal   idle_r      : std_logic; -- to s
  signal   done_r      : std_logic; -- to s
  signal   rdata_r     : std_logic_vector(m_sbi_tgt_i.rdata'range);
  signal   req_m       : std_logic; -- req_r on m_clk_i

begin  -- architecture rtl

  -----------------------------------------------------------------------------
  -- s side
  -----------------------------------------------------------------------------
  -- idle falls at least one cycle of m_clk_i before done rises : in the cycle
  -- of ready, idle_s is 0. The cs of the access that ends starts nothing
  start <= s_sbi_ini_i.cs and not req_r and idle_s;

  process (s_clk_i, s_arst_b_i) is
  begin
    if s_arst_b_i = '0'
    then
      req_r     <= '0';
      ready_r   <= '0';
      abort_r   <= '0';
    elsif rising_edge(s_clk_i)
    then
      ready_r   <= '0';

      if start = '1'
      then
        req_r   <= '1';
        abort_r <= '0';
      end if;

      if req_r = '1'
      then
        -- The response of an aborted access is not for the next one
        if s_sbi_ini_i.cs = '0'
        then
          abort_r <= '1';
        end if;

        if done_s = '1'
        then
          req_r   <= '0';
          ready_r <= s_sbi_ini_i.cs and not abort_r;
        end if;
      end if;
    end if;
  end process;

  -- Without reset : the m side may still use it
  process (s_clk_i) is
  begin
    if rising_edge(s_clk_i)
    then
      if start = '1'
      then
        request_r <= s_sbi_ini_i;
      end if;
    end if;
  end process;

  s_sbi_tgt_o.ready     <= ready_r;
  s_sbi_tgt_o.rdata     <= rdata_r;
  s_sbi_tgt_o.info.name <= to_sbi_name(NAME);

  ins_idle_sync : sync2dffrn
    port map (clk_i => s_clk_i, arst_b_i => s_arst_b_i, d_i => idle_r, q_o => idle_s);

  ins_done_sync : sync2dffrn
    port map (clk_i => s_clk_i, arst_b_i => s_arst_b_i, d_i => done_r, q_o => done_s);

  -----------------------------------------------------------------------------
  -- m side
  -----------------------------------------------------------------------------
  ins_req_sync : sync2dffrn
    port map (clk_i => m_clk_i, arst_b_i => m_arst_b_i, d_i => req_r, q_o => req_m);

  process (m_clk_i, m_arst_b_i) is
  begin
    if m_arst_b_i = '0'
    then
      state_r <= IDLE;
      idle_r  <= '0';
      done_r  <= '0';
    elsif rising_edge(m_clk_i)
    then
      case state_r is
        when IDLE      =>
          if req_m = '1'
          then
            state_r <= ACCESSING;
          end if;

        when ACCESSING =>
          if m_sbi_tgt_i.ready = '1'
          then
            state_r <= DONE;
          end if;

        when DONE      =>
          if req_m = '0'
          then
            state_r <= IDLE;
          end if;
      end case;

      -- Registers : no glitch to the synchronizers
      idle_r  <= '1' when state_r = IDLE else '0';
      done_r  <= '1' when state_r = DONE else '0';
    end if;
  end process;

  process (m_clk_i) is
  begin
    if rising_edge(m_clk_i)
    then
      if state_r = ACCESSING and m_sbi_tgt_i.ready = '1'
      then
        rdata_r <= m_sbi_tgt_i.rdata;
      end if;
    end if;
  end process;

  m_sbi_ini_o.cs        <= '1' when state_r = ACCESSING else '0';
  m_sbi_ini_o.re        <= request_r.re;
  m_sbi_ini_o.we        <= request_r.we;
  m_sbi_ini_o.addr      <= request_r.addr;
  m_sbi_ini_o.wdata     <= request_r.wdata;

end architecture rtl;
