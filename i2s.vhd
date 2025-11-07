library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity INMP441_I2S_MASTER_24BIT is
    Port (
        clk_20MHz    : in  std_logic;
        rst          : in  std_logic;
        SCK_out      : out std_logic;
        WS_out       : out std_logic;
        SD_in        : in  std_logic;
        left_sample  : out std_logic_vector(23 downto 0)
    );
end INMP441_I2S_MASTER_24BIT;

architecture Behavioral of INMP441_I2S_MASTER_24BIT is

    --------------------------------------------------------------------------
    -- Clock Generation Signals (SCK = 20MHz / 8 = 2.5MHz)
    --------------------------------------------------------------------------
    constant DIVIDER_SCK : integer := 8;
    signal sck_cnt  : integer range 0 to DIVIDER_SCK-1 := 0;
    signal SCK_int  : std_logic := '0';
    
    -- WS Generation (SCK / 64)
    signal ws_cnt   : integer range 0 to 63 := 0;
    signal WS_int   : std_logic := '0';

    --------------------------------------------------------------------------
    -- Data Handling Signals
    --------------------------------------------------------------------------
    signal sample_reg    : std_logic_vector(31 downto 0) := (others => '0');
    signal left_latched  : std_logic_vector(23 downto 0) := (others => '0');

    --------------------------------------------------------------------------
    -- Synchronization Signals
    --------------------------------------------------------------------------
    signal rst_q1, rst_sync : std_logic := '1';
    signal SD_sync1, SD_sync2 : std_logic := '0';

begin

    -- Reset synchronizer (Runs on clk_20MHz)
    process(clk_20MHz)
    begin
        if rising_edge(clk_20MHz) then
            rst_q1   <= rst;
            rst_sync <= rst_q1;
        end if;
    end process;

    --------------------------------------------------------------------------
    -- PROCESS 1: Generate SCK (2.5MHz) and WS
    --------------------------------------------------------------------------
    process(clk_20MHz)
    begin
        if rising_edge(clk_20MHz) then
            if rst_sync = '1' then
                sck_cnt <= 0; SCK_int <= '0';
                ws_cnt  <= 0; WS_int  <= '0';
            else
                -- SCK Divider
                if sck_cnt = (DIVIDER_SCK / 2 - 1) then
                    sck_cnt <= 0;
                    SCK_int <= not SCK_int;

                    if SCK_int = '1' then 
                        -- WS Divider
                        if ws_cnt = 63 then
                            ws_cnt <= 0;
                            WS_int <= '0';
                        else
                            ws_cnt <= ws_cnt + 1;
                            if ws_cnt = 31 then 
                                WS_int <= '1';
                            end if;
                        end if;
                    end if;
                else
                    sck_cnt <= sck_cnt + 1;
                end if;
            end if;
        end if;
    end process;

    SCK_out <= SCK_int;
    WS_out  <= WS_int;

    --------------------------------------------------------------------------
    -- PROCESS 2: Sync SD_in
    --------------------------------------------------------------------------
    process(SCK_int)
    begin
        if rising_edge(SCK_int) then 
            if rst_sync = '1' then
                SD_sync1 <= '0'; SD_sync2 <= '0';
            else
                SD_sync1 <= SD_in;
                SD_sync2 <= SD_sync1;
            end if;
        end if;
    end process;

    --------------------------------------------------------------------------
    -- PROCESS 3: Shift and Latch (Final Bit Reversal)
    --------------------------------------------------------------------------
    process(SCK_int)
        -- Counter for 24 shifts + 1 skip
        variable bit_cnt_var : integer range -1 to 24 := -1; 
        variable new_sample : std_logic_vector(31 downto 0);
        variable prev_WS    : std_logic := '1';
        -- Variable เพื่อเก็บข้อมูลที่ถูกกลับบิตแล้ว
        variable reversed_data : std_logic_vector(23 downto 0); 
    begin
        -- Shift on Rising Edge
        if rising_edge(SCK_int) then
            if rst_sync = '1' then
                sample_reg   <= (others => '0');
                left_latched <= (others => '0');
                bit_cnt_var  := -1; 
                prev_WS := '1';
            else
                
                -- Latch (ถ่ายโอน Parallel Data) บน WS RISING edge
                if (prev_WS = '0' and WS_int = '1') then 
                    
                    -- *** FIX: Explicit Bit Reversal ***
                    -- เนื่องจาก Logic Analyzer ยืนยันว่าบิตกลับด้าน
                    for i in 0 to 23 loop
                        -- Map: MSB ของเสียง (sample_reg(31)) ไปที่ LSB output (left_latched(0))
                        -- Map: LSB ของเสียง (sample_reg(8)) ไปที่ MSB output (left_latched(23))
                        reversed_data(i) := sample_reg(31 - i); 
                    end loop;

                    -- Assign the reversed data (Non-blocking)
                    left_latched <= reversed_data;
                    
                    bit_cnt_var  := -1; 
                    sample_reg   <= (others => '0');
                end if;
                prev_WS := WS_int;

                if WS_int = '0' then  -- Left channel (Shifting)
                    
                    -- Cycle 1 (bit_cnt_var = -1 -> 0): Skip the shift operation (1-bit delay)
                    if bit_cnt_var = -1 then 
                        bit_cnt_var := 0; 
                    
                    -- Cycle 2 onwards: Perform EXACTLY 24 shifts (bit_cnt_var = 0 to 23)
                    elsif bit_cnt_var < 24 then 
                        -- Shift Left (MSB-First)
                        new_sample := SD_sync2 & sample_reg(31 downto 1);
                        sample_reg <= new_sample;
                        
                        bit_cnt_var := bit_cnt_var + 1;
                    end if;
                    
                else -- WS_int = '1' (Right channel)
                    bit_cnt_var := -1; 
                end if;
            end if;
        end if;
    end process;

    left_sample <= left_latched;

end Behavioral;