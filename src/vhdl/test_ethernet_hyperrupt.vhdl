-- Run with: make ethhyperruptsimulate USE_LOCAL_GHDL=1
-- Exercise the actual RMII receiver and mapped registers with unrelated CPU/RX
-- clocks, valid Ethernet FCS, and ordinary traffic ahead of the trigger frame.
-- Optional ten_megabit=true exercises the handshake with CRC checking bypassed:
-- the existing receiver holds CRC D_VALID across multiple 50 MHz cycles at
-- 10 Mbit. CRC acceptance/rejection is tested in the default 100 Mbit run.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity test_ethernet_hyperrupt is
  generic (
    cpu_half_period_ns : positive := 13;
    ten_megabit : boolean := false
  );
end entity;

architecture test of test_ethernet_hyperrupt is
  -- Lost hyperrupts are repeated after 1 ms at either speed.
  function dibits_per_ms return positive is
  begin
    if ten_megabit then return 5000; else return 50000; end if;
  end function;
  constant retry_dibits : positive := dibits_per_ms;
  signal clock : std_logic := '0';
  signal clock50 : std_logic := '0';
  signal clock200 : std_logic := '0';
  signal done : boolean := false;
  signal reset : std_logic := '0';
  signal load_enable : std_logic := '1';
  signal remote_enable : std_logic := '1';
  signal mdio : std_logic := 'Z';
  signal rxd : unsigned(1 downto 0) := "00";
  signal rxdv : std_logic := '0';
  signal ethernet_cs : std_logic := '0';
  signal address : unsigned(19 downto 0) := (others => '0');
  signal rd, wr : std_logic := '0';
  signal wdata : unsigned(7 downto 0) := x"00";
  signal rdata : unsigned(7 downto 0);
  signal key_toggle : std_logic;
  signal keycode : unsigned(15 downto 0);
  signal hyperrupts, keys : natural := 0;

  signal frame_start, frame_done : std_logic := '0';
  -- 0 = ordinary frame, 1 = hyperrupt, 2 = ordinary key, 3 = bad signature,
  -- 4 = signature at end of data, with $8000 only in the FCS (CRC bypassed).
  signal frame_kind : natural := 0;
  signal frame_id : natural := 0;
  signal frame_bytes : positive := 128;
  signal bad_crc, bad_mac : boolean := false;
  type bytes_t is array(natural range <>) of unsigned(7 downto 0);
  constant signature : bytes_t :=
    (x"65", x"47", x"53", x"4b", x"45", x"59", x"43", x"4f", x"44", x"45");
begin
  clock <= not clock after cpu_half_period_ns * 1 ns when not done else '0';
  clock50 <= not clock50 after 10 ns when not done else '0';
  clock200 <= not clock200 after 2.5 ns when not done else '0';

  dut: entity work.ethernet
    generic map(num_buffers => 4, hyperrupt_rx_stale_timeout_counter_bits => 16, -- stale after 2^15 cycles, under 1 ms
                hyperrupt_retry_dibits => retry_dibits)
    port map (
      clock => clock, clock50mhz => clock50, clock200 => clock200,
      reset => reset, irq => open, ethernet_cs => ethernet_cs,
      cpu_ethernet_stream => open,
      eth_remote_control => remote_enable, eth_load_enable => load_enable,
      eth_mdio => mdio, eth_mdc => open, eth_reset => open,
      eth_rxd_in => rxd, eth_txd_out => open, eth_txen_out => open,
      eth_rxdv_in => rxdv, eth_rxer => '0', eth_interrupt => '0',
      fastio_addr => address, fastio_write => wr, fastio_read => rd,
      fastio_wdata => wdata, fastio_rdata => rdata,
      buffer_moby_toggle => '0', buffer_offset => (others => '0'),
      buffer_address => open, buffer_rdata => x"00",
      instruction_strobe => '0', raster_number => (others => '0'),
      vicii_raster => (others => '0'), badline_toggle => '0',
      debug_vector => (others => '0'), d031_write_toggle => '0',
      cpu_arrest => open, eth_keycode_toggle => key_toggle, eth_keycode => keycode
    );

  process(key_toggle)
  begin
    if key_toggle'event and (key_toggle = '0' or key_toggle = '1') then
      if keycode = x"8000" then
        assert rxdv = '0' report "Hyperrupt before end of frame" severity failure;
        hyperrupts <= hyperrupts + 1;
      else
        assert keycode = x"0001" report "Unexpected ordinary keycode" severity failure;
        keys <= keys + 1;
      end if;
    end if;
  end process;

  -- Independent PHY producer lets the CPU ACK while another frame is on wire.
  process
    variable crc : unsigned(31 downto 0);
    variable b : unsigned(7 downto 0);
    procedure send_byte(value : unsigned(7 downto 0)) is
    begin
      for dibit in 0 to 3 loop
        wait until falling_edge(clock50);
        if ten_megabit then
          for tick in 1 to 9 loop wait until falling_edge(clock50); end loop;
        end if;
        rxdv <= '1';
        rxd <= value(dibit*2+1 downto dibit*2);
      end loop;
    end procedure;
  begin
    wait until frame_start'event;
    for i in 0 to 6 loop
      send_byte(x"55");
    end loop;
    send_byte(x"d5");
    crc := x"ffffffff";
    for i in 0 to frame_bytes-1 loop
      b := x"00";
      if i < 6 then
        b := x"ff";
        if bad_mac then b := x"04"; end if;
      elsif i = 14 then
        b := to_unsigned(frame_id, 8);
      elsif frame_kind /= 0 and i >= 98 and i < 108 then
        b := signature(i-98);
        if frame_kind = 3 and i = 98 then b := x"64"; end if;
      elsif frame_kind /= 0 and i = 108 then
        if frame_kind = 2 then b := x"01"; end if;
      elsif frame_kind /= 0 and i = 109 then
        if frame_kind /= 2 then b := x"80"; end if;
      elsif frame_kind /= 0 and i = 110 then
        b := x"a9"; -- HYPPO entry at buffer offset 112
      elsif frame_kind /= 0 and i = 112 then
        b := x"60"; -- LDA #0 / RTS
      end if;
      send_byte(b);
      crc(7 downto 0) := crc(7 downto 0) xor b;
      for bitno in 0 to 7 loop
        if crc(0) = '1' then
          crc := shift_right(crc, 1) xor x"edb88320";
        else
          crc := shift_right(crc, 1);
        end if;
      end loop;
    end loop;
    crc := not crc;
    if bad_crc then crc(0) := not crc(0); end if;
    if frame_kind = 4 then crc := x"00008000"; end if;
    for i in 0 to 3 loop
      send_byte(crc(i*8+7 downto i*8));
    end loop;
    wait until falling_edge(clock50);
    if ten_megabit then
      for tick in 1 to 9 loop wait until falling_edge(clock50); end loop;
    end if;
    rxdv <= '0';
    rxd <= "00";
    frame_done <= frame_start;
  end process;

  process
    variable value : unsigned(7 downto 0);
    variable count : natural;
    procedure write_reg(reg : natural; data : natural) is
    begin
      wait until falling_edge(clock);
      address <= to_unsigned(reg, 20);
      wdata <= to_unsigned(data, 8);
      ethernet_cs <= '1';
      wr <= '1';
      wait until falling_edge(clock);
      wr <= '0';
      ethernet_cs <= '0';
      wait for 150 ns;
    end procedure;
    procedure read_byte(reg : natural; variable data : out unsigned(7 downto 0)) is
    begin
      wait until falling_edge(clock);
      address <= to_unsigned(reg, 20);
      if reg < 16#de800# then ethernet_cs <= '1';
      else ethernet_cs <= '0'; end if;
      rd <= '1';
      wait for 150 ns;
      data := rdata;
      rd <= '0';
      ethernet_cs <= '0';
    end procedure;
    procedure expect_byte(reg : natural; expected : natural) is
      variable data : unsigned(7 downto 0);
    begin
      read_byte(reg, data);
      assert data = to_unsigned(expected, 8)
        report "Wrong mapped byte at " & integer'image(reg)
          & ": expected " & integer'image(expected)
          & ", got " & integer'image(to_integer(data)) severity failure;
    end procedure;
    procedure expect_pending(expected : std_logic) is
      variable data : unsigned(7 downto 0);
    begin
      read_byte(16#d36e0#, data);
      assert data(5) = expected report "Wrong hyperrupt pending status" severity failure;
    end procedure;
    procedure next_frame is
    begin
      write_reg(16#d36e1#, 1);
      write_reg(16#d36e1#, 3);
    end procedure;
    procedure controller_reset is
    begin
      write_reg(16#d36e0#, 0);
      wait for 500 ns;
      write_reg(16#d36e0#, 3);
      -- Filter on, broadcast/multicast accepted, CRC check on, phase 0.
      write_reg(16#d36e5#, 16#31#);
      if ten_megabit then
        write_reg(16#d36e5#, 16#33#); -- existing 10 Mbit CRC limitation
        write_reg(16#d36e4#, 16#10#);
      end if;
      wait for 1 us;
      expect_pending('0');
    end procedure;
    procedure launch_frame(kind : natural; id : natural;
      corrupt : boolean := false; wrong_mac : boolean := false;
      length : positive := 128) is
    begin
      frame_kind <= kind;
      frame_id <= id;
      bad_crc <= corrupt;
      bad_mac <= wrong_mac;
      frame_bytes <= length;
      frame_start <= not frame_start;
    end procedure;
    procedure await_frame is
    begin
      wait until frame_done'event;
      wait for 3 us;
      if ten_megabit then wait for 17 us; end if;
    end procedure;
    procedure send_frame(kind : natural; id : natural;
      corrupt : boolean := false; wrong_mac : boolean := false;
      length : positive := 128) is
    begin
      launch_frame(kind, id, corrupt, wrong_mac, length);
      await_frame;
    end procedure;
  begin
    wait for 500 ns;
    reset <= '1';
    controller_reset;
    report "TEST: completed trigger overrides an older queued frame";
    send_frame(0, 11);
    count := hyperrupts;
    launch_frame(1, 22);
    -- At 100 Mbit, keycode has arrived at 10 us but frame is incomplete.
    wait for 10 us;
    assert hyperrupts = count report "Premature hyperrupt" severity failure;
    expect_pending('0');
    await_frame;
    assert hyperrupts = count+1 report "Missing completed-frame hyperrupt" severity failure;
    expect_pending('1');
    expect_byte(16#de800#, 132); -- 128 bytes plus four FCS bytes
    read_byte(16#de801#, value);
    if not ten_megabit then
      assert value(7) = '0' report "Valid FCS marked bad" severity failure;
    end if;
    expect_byte(16#de810#, 22);
    expect_byte(16#de870#, 16#a9#);
    expect_byte(16#de872#, 16#60#);

    report "TEST: normal pops and incoming traffic cannot change forced frame";
    next_frame;
    send_frame(0, 33);
    send_frame(1, 44);
    assert hyperrupts = count+1 report "Repeated hyperrupt while held" severity failure;
    expect_byte(16#de810#, 22);
    write_reg(16#d36e4#, 2);
    write_reg(16#d36e4#, 2); -- ACK with no pending frame must do nothing
    expect_pending('0');
    expect_byte(16#de810#, 0); -- original CPU buffer, not implicitly popped
    next_frame;
    expect_byte(16#de810#, 11);
    next_frame;
    expect_byte(16#de810#, 22); -- ACK did not consume it
    send_frame(0, 55);
    next_frame;
    expect_byte(16#de810#, 55);

    report "TEST: trigger and normal queue continue across ring wrap";
    send_frame(1, 66);
    expect_pending('1');
    expect_byte(16#de810#, 66);
    write_reg(16#d36e4#, 2);
    next_frame;
    expect_byte(16#de810#, 66);

    report "TEST: ACK during traffic discards that partial frame";
    controller_reset;
    send_frame(1, 70);
    launch_frame(0, 71);
    wait for 2 us;
    write_reg(16#d36e4#, 2);
    await_frame;
    send_frame(0, 72);
    next_frame;
    expect_byte(16#de810#, 70);
    next_frame;
    expect_byte(16#de810#, 72);

    report "TEST: ordinary keys keep working without holding RX";
    controller_reset;
    count := keys;
    send_frame(2, 80);
    assert keys = count+1 report "Ordinary key event missing" severity failure;
    expect_pending('0');
    send_frame(0, 81);
    next_frame;
    next_frame;
    expect_byte(16#de810#, 81);

    report "TEST: rejected and truncated magic frames never hold RX";
    for rejection in 0 to 3 loop
      if ten_megabit and rejection = 0 then next; end if;
      controller_reset;
      count := hyperrupts;
      case rejection is
        when 0 => send_frame(1, 90, corrupt => true);
        when 1 => send_frame(1, 90, wrong_mac => true);
        when 2 => send_frame(3, 90);
        when others => send_frame(1, 90, length => 104);
      end case;
      assert hyperrupts = count report "Rejected frame generated hyperrupt" severity failure;
      expect_pending('0');
      send_frame(0, 91);
      next_frame;
      if rejection >= 2 then next_frame; end if;
      expect_byte(16#de810#, 91);
    end loop;

    report "TEST: FCS bytes cannot supply a missing hyperrupt keycode";
    controller_reset;
    count := hyperrupts;
    write_reg(16#d36e5#, 16#33#); -- accept the deliberately chosen FCS
    send_frame(4, 94, length => 108);
    assert hyperrupts = count report "Keycode in FCS generated hyperrupt" severity failure;
    expect_pending('0');
    send_frame(0, 95);
    next_frame;
    next_frame;
    expect_byte(16#de810#, 95);

    report "TEST: disabled loading and a full ring never hold RX";
    controller_reset;
    count := hyperrupts;
    load_enable <= '0';
    send_frame(1, 100);
    assert hyperrupts = count report "Disabled loading generated hyperrupt" severity failure;
    expect_pending('0');
    load_enable <= '1';
    controller_reset;
    send_frame(0, 101);
    send_frame(0, 102);
    send_frame(0, 103);
    send_frame(1, 104);
    assert hyperrupts = count report "Full ring generated unbuffered hyperrupt" severity failure;
    expect_pending('0');
    for id in 101 to 103 loop
      next_frame;
      expect_byte(16#de810#, id);
    end loop;

    report "TEST: a stale full ring drops its oldest frame for a trigger";
    controller_reset;
    count := hyperrupts;
    send_frame(0, 121);
    send_frame(0, 122);
    send_frame(0, 123);
    wait for 1 ms; -- nobody pops: the ring goes stale
    send_frame(1, 124);
    assert hyperrupts = count+1 report "Trigger lost in stale full ring" severity failure;
    expect_pending('1');
    expect_byte(16#de810#, 124);
    expect_byte(16#de870#, 16#a9#);
    write_reg(16#d36e4#, 2);
    expect_pending('0');

    report "TEST: a lost hyperrupt is signalled again until ACK";
    controller_reset;
    count := hyperrupts;
    send_frame(1, 130); -- nobody reacts: the event got lost
    assert hyperrupts = count+1 report "Missing hyperrupt" severity failure;
    wait until hyperrupts = count+2 for 1500 us;
    assert hyperrupts = count+2 report "Lost hyperrupt not signalled again" severity failure;
    wait until hyperrupts = count+3 for 1500 us;
    assert hyperrupts = count+3 report "Hyperrupt not repeated until ACK" severity failure;
    expect_pending('1');
    expect_byte(16#de810#, 130); -- the frame is still presented
    expect_byte(16#de870#, 16#a9#);
    write_reg(16#d36e4#, 2);
    expect_pending('0');
    wait for 1500 us;
    assert hyperrupts = count+3 report "Hyperrupt repeated after ACK" severity failure;
    send_frame(1, 131); -- and RX is running again
    assert hyperrupts = count+4 report "Trigger failed after a repeat" severity failure;
    expect_byte(16#de810#, 131);
    write_reg(16#d36e4#, 2);
    expect_pending('0');
    report "TEST: reset releases a held frame and next trigger works";
    controller_reset;
    send_frame(1, 110);
    expect_pending('1');
    controller_reset;
    count := hyperrupts;
    send_frame(1, 111);
    assert hyperrupts = count+1 report "Trigger failed after reset" severity failure;
    expect_pending('1');
    expect_byte(16#de810#, 111);
    write_reg(16#d36e4#, 2);
    expect_pending('0');
    report "PASS: Ethernet hyperrupt handshake";
    done <= true;
    wait;
  end process;

  process
  begin
    wait for 40 ms;
    assert done report "Ethernet hyperrupt test timed out" severity failure;
    wait;
  end process;
end architecture;
