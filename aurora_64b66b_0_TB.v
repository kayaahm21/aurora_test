///////////////////////////////////////////////////////////////////////////////
//
//  aurora_64b66b_0_TB  --  TLAST TESTI
//
//  Xilinx example design testbench'i uzerine degistirilmis versiyon.
//
//  Soru: TAY tarafindaki USER TX arayuzunden tlast gonderilmezse, SIFPGA
//        tarafindaki USER RX'e cikmadan icerde (pipeline/register) kac beat kalir?
//
//  DUT1 (aurora_example_1_i) = TAY     -> TX tarafi kullaniliyor
//  DUT2 (aurora_example_2_i) = SIFPGA  -> RX tarafi izleniyor
//  Seri hat: DUT1 TX -> DUT2 RX (TB'deki capraz baglanti aynen duruyor)
//
//  Yontem:
//    - DUT1'in FRAME_GEN'i, TX AXI sinyallerine "force" yapilarak devre disi
//      birakilir; core'a TB'nin urettigi veri girer.
//    - Her turda: tlast=0 ile N beat gonderilir, WAIT_NO_TLAST_NS beklenir,
//      (TAY'in kabul ettigi) - (SIFPGA'dan cikan) = ICERIDE KALAN hesaplanir.
//    - Sonra tlast=1 ile kapanis beat'i gonderilir, hepsinin ciktigi dogrulanir.
//    - Veri formati: 64'hCAFE_TTTT_IIIIIIII  (TTTT = tur no, IIIIIIII = beat no)
//
//  Orijinal TB'den kaldirilanlar:
//    - channel_up'tan ~12.8us sonra $finish eden blok
//    - DATA_ERR_COUNT>0 ise "Test Fail" deyip duran kontrol
//      (DUT2'nin FRAME_CHECK'i bizim sayac verimizi LFSR beklentisine uymadigi
//       icin hata sayar; bu beklenen bir durumdur, sonucu etkilemez)
//
///////////////////////////////////////////////////////////////////////////////

`timescale 1 ns / 1 fs

module aurora_64b66b_0_TB;

//*************************Parameter Declarations**************************
   parameter       TIME_UNIT  = 1; // Do not modify this parameter.
   parameter       SIM_MAX_TIME  = 99999999*TIME_UNIT; //To quit the simulation
   parameter       HALF_SIM_MAX_TIME  = SIM_MAX_TIME/2;

   parameter       CLOCKPERIOD_1 = 4.000 *TIME_UNIT;   // 250 MHz refclk
   parameter       CLOCKPERIOD_2 = 4.000 *TIME_UNIT;
   parameter       USER_CLK_PERIOD = 12.8*TIME_UNIT;    // 78.125 MHz user_clk

   parameter       INIT_CLOCKPERIOD_1 = 20.000 *TIME_UNIT; // 50 MHz init clk
   parameter       INIT_CLOCKPERIOD_2 = 20.000 *TIME_UNIT;

   //------------------ TLAST testi ayarlari ------------------
   parameter       NUM_ROUNDS        = 6;       // kac farkli N denenecek
   parameter       WAIT_NO_TLAST_NS  = 20000;   // tlast'siz bekleme suresi (20 us)
   parameter       WAIT_AFTER_NS     = 10000;   // tlast sonrasi bekleme (10 us)

//************************Internal Register Declarations*****************************

     //Freerunning Clock
       reg                reference_clk_1_n_r;
       reg                reference_clk_2_n_r;
       reg                init_clk_1_n_r;
       reg                init_clk_2_n_r;
       reg                init_clk_1_r;
       reg                init_clk_2_r;
       wire               init_clk_1;
       wire               init_clk_2;

     //Global signals
       reg                gsr_r;
       reg                gts_r;
       reg                reset_tx;
       reg                reset_rx;
       reg                pma_init_r;
       reg                gsr_done;

//********************************Wire Declarations**********************************

       wire               reference_clk_1_p_r;
       wire               reference_clk_2_p_r;
       wire               init_clk_1_p_r;
       wire               init_clk_2_p_r;

 //Dut1
       wire               tx_hard_err_1_i;
       wire               tx_soft_err_1_i;
       wire               rx_hard_err_1_i;
       wire               soft_err_1_i;
       wire               tx_channel_up_1_i;
       wire               tx_lane_up_1_i;
       wire               rx_channel_up_1_i;
       wire               rx_lane_up_1_i;
       wire               rxp_1_i;
       wire               rxn_1_i;
       wire               txp_1_i;
       wire               txn_1_i;
       wire    [0:7]      data_err_count_1_o;
       wire               ufc_err_1_o;

 //Dut2
       wire               tx_hard_err_2_i;
       wire               tx_soft_err_2_i;
       wire               rx_hard_err_2_i;
       wire               soft_err_2_i;
       wire               tx_channel_up_2_i;
       wire               tx_lane_up_2_i;
       wire               rx_channel_up_2_i;
       wire               rx_lane_up_2_i;
       wire               rxp_2_i;
       wire               rxn_2_i;
       wire               txp_2_i;
       wire               txn_2_i;
       wire    [0:7]      data_err_count_2_o;
       wire               ufc_err_2_o;

     // CRC status
       wire               crc_pass_fail_n_1;
       wire               crc_pass_fail_n_2;
       wire               crc_valid_1;
       wire               crc_valid_2;

       reg                channel_up1 = 1'b0;
       reg                channel_up2 = 1'b0;
       reg                channel_up3 = 1'b0;
       reg                channel_up4 = 1'b0;

//*********************************Main Body of Code**********************************

     //_________________________Serial Connections________________
     assign   rxn_1_i        =    txn_2_i;
     assign   rxp_1_i        =    txp_2_i;
     assign   rxn_2_i        =    txn_1_i;   // TAY TX -> SIFPGA RX
     assign   rxp_2_i        =    txp_1_i;

     //__________________________Global Signals_____________________________
     initial
         begin
             gts_r      = 1'b0;
             gsr_r      = 1'b1;
             gsr_done   = 1'b0;
             reset_tx   = 1'b1;
             reset_rx   = 1'b1;
             pma_init_r = 1'b1;
             gsr_r      = 1'b0;
             repeat(1600) @(posedge init_clk_1_n_r);
             gsr_done   = 1'b1;
             pma_init_r = 1'b0;
             repeat(130) @(posedge init_clk_1_n_r);
             reset_rx   = 1'b0;
             #(10*TIME_UNIT) reset_tx   = 1'b0;
     end

     //____________________________Clocks____________________________
     initial reference_clk_1_n_r = 1'b0;
     always  #(CLOCKPERIOD_1 / 2) reference_clk_1_n_r = !reference_clk_1_n_r;
     assign reference_clk_1_p_r = !reference_clk_1_n_r;

     initial reference_clk_2_n_r = 1'b0;
     always  #(CLOCKPERIOD_2 / 2) reference_clk_2_n_r = !reference_clk_2_n_r;
     assign reference_clk_2_p_r = !reference_clk_2_n_r;

     initial init_clk_1_n_r = 1'b0;
     always #(INIT_CLOCKPERIOD_1 / 2) init_clk_1_n_r = !init_clk_1_n_r;
     assign init_clk_1_p_r = !init_clk_1_n_r;

     initial init_clk_1_r = 1'b0;
     always #(INIT_CLOCKPERIOD_1 / 2) init_clk_1_r = !init_clk_1_r;
     assign init_clk_1 = !init_clk_1_r;

     initial init_clk_2_n_r = 1'b0;
     always #(INIT_CLOCKPERIOD_2 / 2) init_clk_2_n_r = !init_clk_2_n_r;
     assign init_clk_2_p_r = !init_clk_2_n_r;

     initial init_clk_2_r = 1'b0;
     always #(INIT_CLOCKPERIOD_2 / 2) init_clk_2_r = !init_clk_2_r;
     assign init_clk_2 = !init_clk_2_r;

     //________________________Instantiate Dut 1 (TAY) ________________
aurora_64b66b_0_exdes aurora_example_1_i
 (
     .TX_HARD_ERR(tx_hard_err_1_i),
     .TX_SOFT_ERR(tx_soft_err_1_i),
     .RX_HARD_ERR(rx_hard_err_1_i),
     .RX_SOFT_ERR(soft_err_1_i),
     .TX_LANE_UP(tx_lane_up_1_i),
     .TX_CHANNEL_UP(tx_channel_up_1_i),
     .RX_LANE_UP(rx_lane_up_1_i),
     .RX_CHANNEL_UP(rx_channel_up_1_i),
     .CRC_PASS_FAIL_N (crc_pass_fail_n_1),
     .CRC_VALID (crc_valid_1),
     .INIT_CLK_P(init_clk_1_p_r),
     .INIT_CLK_N(init_clk_1_n_r),
     .PMA_INIT(pma_init_r),
     .GTHQ0_P(reference_clk_1_p_r),
     .GTHQ0_N(reference_clk_1_n_r),
     .RXP(rxp_1_i),
     .RXN(rxn_1_i),
     .TXP(txp_1_i),
     .TXN(txn_1_i),
     .DATA_ERR_COUNT(data_err_count_1_o),
     .UFC_ERR(ufc_err_1_o),
     .TX_RESET(reset_tx),
     .RX_RESET(reset_rx)
 );

     //________________________Instantiate Dut 2 (SIFPGA) ________________
aurora_64b66b_0_exdes aurora_example_2_i
 (
     .TX_HARD_ERR(tx_hard_err_2_i),
     .TX_SOFT_ERR(tx_soft_err_2_i),
     .RX_HARD_ERR(rx_hard_err_2_i),
     .RX_SOFT_ERR(soft_err_2_i),
     .TX_LANE_UP(tx_lane_up_2_i),
     .TX_CHANNEL_UP(tx_channel_up_2_i),
     .RX_LANE_UP(rx_lane_up_2_i),
     .RX_CHANNEL_UP(rx_channel_up_2_i),
     .CRC_PASS_FAIL_N (crc_pass_fail_n_2),
     .CRC_VALID (crc_valid_2),
     .INIT_CLK_P(init_clk_2_p_r),
     .INIT_CLK_N(init_clk_2_n_r),
     .PMA_INIT(pma_init_r),
     .GTHQ0_P(reference_clk_2_n_r),
     .GTHQ0_N(reference_clk_2_p_r),
     .RXP(rxp_2_i),
     .RXN(rxn_2_i),
     .TXP(txp_2_i),
     .TXN(txn_2_i),
     .DATA_ERR_COUNT(data_err_count_2_o),
     .UFC_ERR(ufc_err_2_o),
     .TX_RESET(reset_tx),
     .RX_RESET(reset_rx)
 );

     //____________________ channel_up mesajlari (orijinal TB'den) ____________________
     always @ (posedge tx_channel_up_1_i or posedge tx_channel_up_2_i or
               posedge rx_channel_up_1_i or posedge rx_channel_up_2_i)
     begin
        if(tx_channel_up_1_i == 1 && !channel_up1) begin
           $display("aurora_64b66b_0_TB : @Time : %0t TX_CHANNEL_UP is asserted in DUT1 (TAY)", $time);
           channel_up1 = 1'b1;
        end
        if(tx_channel_up_2_i == 1 && !channel_up2) begin
           $display("aurora_64b66b_0_TB : @Time : %0t TX_CHANNEL_UP is asserted in DUT2", $time);
           channel_up2 = 1'b1;
        end
        if(rx_channel_up_1_i == 1 && !channel_up3) begin
           $display("aurora_64b66b_0_TB : @Time : %0t RX_CHANNEL_UP is asserted in DUT1", $time);
           channel_up3 = 1'b1;
        end
        if(rx_channel_up_2_i == 1 && !channel_up4) begin
           $display("aurora_64b66b_0_TB : @Time : %0t RX_CHANNEL_UP is asserted in DUT2 (SIFPGA)", $time);
           channel_up4 = 1'b1;
        end
     end

//==========================================================================================
//                                   TLAST TESTI
//==========================================================================================

     // TAY (DUT1) ve SIFPGA (DUT2) user clock'lari ve AXI sinyalleri
     wire         clk_tay     = aurora_example_1_i.user_clk_i;
     wire         clk_sif     = aurora_example_2_i.user_clk_i;
     wire         tay_tready  = aurora_example_1_i.tx_tready_i;

     wire [63:0]  sif_tdata   = aurora_example_2_i.rx_tdata_i;
     wire         sif_tvalid  = aurora_example_2_i.rx_tvalid_i;
     wire [7:0]   sif_tkeep   = aurora_example_2_i.rx_tkeep_i;
     wire         sif_tlast   = aurora_example_2_i.rx_tlast_i;

     // TB'nin surdugu TX AXI sinyalleri
     reg  [63:0]  t_tdata  = 64'd0;
     reg          t_tvalid = 1'b0;
     reg          t_tlast  = 1'b0;
     reg  [7:0]   t_tkeep  = 8'hFF;

     // sayaclar
     integer      tx_total = 0;   // TAY'in kabul ettigi beat (tvalid & tready)
     integer      rx_total = 0;   // SIFPGA'dan cikan beat (m_axi_rx_tvalid)
     integer      tx_mark, rx_mark, held, leftover;
     integer      r;

     integer      N_LIST   [0:NUM_ROUNDS-1];
     integer      HELD_RES [0:NUM_ROUNDS-1];
     integer      LEFT_RES [0:NUM_ROUNDS-1];

     initial begin
        N_LIST[0] = 1;
        N_LIST[1] = 2;
        N_LIST[2] = 3;
        N_LIST[3] = 4;
        N_LIST[4] = 5;
        N_LIST[5] = 10;
     end

     //---------------- DUT1 FRAME_GEN'i devre disi birak ----------------
     // Sifir aninda force ediliyor: core FRAME_GEN'den hicbir veri gormez.
     initial begin
        force aurora_example_1_i.tx_tdata_i      = t_tdata;
        force aurora_example_1_i.tx_tvalid_i     = t_tvalid;
        force aurora_example_1_i.tx_tlast_i      = t_tlast;
        force aurora_example_1_i.tx_tkeep_i      = t_tkeep;
        force aurora_example_1_i.ufc_tx_req_i    = 1'b0;   // UFC kapali
        force aurora_example_1_i.ufc_tx_tvalid_i = 1'b0;
     end

     //---------------- N beat'lik burst gonderen task ----------------
     // n          : gonderilecek beat sayisi
     // round      : tur no (veride gorunur)
     // start_idx  : ilk beat'in numarasi
     // last_final : 1 ise son beat'te tlast=1
     task send_burst;
        input integer n;
        input integer round;
        input integer start_idx;
        input         last_final;
        integer i;
        begin
           @(posedge clk_tay); #1;
           i        = 0;
           t_tdata  = {16'hCAFE, round[15:0], start_idx[31:0]};
           t_tlast  = (last_final && n == 1);
           t_tvalid = 1'b1;
           while (i < n) begin
              @(posedge clk_tay);
              if (tay_tready) begin            // bu kenarda el sikisma oldu
                 i = i + 1;
                 #1;
                 if (i < n) begin
                    t_tdata = {16'hCAFE, round[15:0], start_idx[31:0] + i[31:0]};
                    t_tlast = (last_final && i == n-1);
                 end else begin
                    t_tvalid = 1'b0;
                    t_tlast  = 1'b0;
                 end
              end
           end
        end
     endtask

     //---------------- TAY TX monitoru ----------------
     always @(posedge clk_tay)
        if (t_tvalid && tay_tready) begin
           tx_total = tx_total + 1;
           $display("  TAY    TX  @%0t  data=%h keep=%h last=%b   (toplam gonderilen=%0d)",
                    $time, t_tdata, t_tkeep, t_tlast, tx_total);
        end

     //---------------- SIFPGA RX monitoru ----------------
     always @(posedge clk_sif)
        if (sif_tvalid) begin
           rx_total = rx_total + 1;
           $display("  SIFPGA RX  @%0t  data=%h keep=%h last=%b   (toplam alinan=%0d)",
                    $time, sif_tdata, sif_tkeep, sif_tlast, rx_total);
        end

     //---------------- SIFPGA CRC sonucu ----------------
     always @(posedge clk_sif)
        if (crc_valid_2)
           $display("  SIFPGA CRC @%0t  %s", $time, crc_pass_fail_n_2 ? "PASS" : "FAIL");

     //---------------- Ana test akisi ----------------
     initial begin
        wait (tx_channel_up_1_i && rx_channel_up_2_i);
        $display("\n### Link hazir (TAY TX + SIFPGA RX channel_up) @%0t", $time);
        repeat (500) @(posedge clk_tay);

        for (r = 0; r < NUM_ROUNDS; r = r + 1) begin
           tx_mark = tx_total;
           rx_mark = rx_total;

           $display("\n==================== TUR %0d : N = %0d beat, tlast YOK ====================",
                    r, N_LIST[r]);
           send_burst(N_LIST[r], r, 1, 1'b0);
           #(WAIT_NO_TLAST_NS);

           held = (tx_total - tx_mark) - (rx_total - rx_mark);
           HELD_RES[r] = held;
           $display("### TUR %0d : %0d us sonra -> TAY kabul=%0d, SIFPGA cikti=%0d, ICERIDE KALAN=%0d",
                    r, WAIT_NO_TLAST_NS/1000, tx_total - tx_mark, rx_total - rx_mark, held);

           $display("--- TUR %0d : tlast=1 ile kapanis beat'i gonderiliyor", r);
           send_burst(1, r, N_LIST[r] + 1, 1'b1);
           #(WAIT_AFTER_NS);

           leftover = (tx_total - tx_mark) - (rx_total - rx_mark);
           LEFT_RES[r] = leftover;
           $display("### TUR %0d : tlast sonrasi -> TAY kabul=%0d, SIFPGA cikti=%0d, kalan=%0d %s",
                    r, tx_total - tx_mark, rx_total - rx_mark, leftover,
                    (leftover == 0) ? "(hepsi cikti, veri kaybi yok)" : "(!! HALA ICERIDE VERI VAR)");
        end

        $display("\n#####################################################################");
        $display("#  OZET: tlast gonderilmezse SIFPGA RX'e cikmayan beat sayisi");
        $display("#  (1 beat = 64 bit AXI4-Stream kelimesi)");
        $display("#--------------------------------------------------------------------");
        for (r = 0; r < NUM_ROUNDS; r = r + 1)
           $display("#  N = %2d  ->  iceride kalan = %0d   | tlast sonrasi kalan = %0d",
                    N_LIST[r], HELD_RES[r], LEFT_RES[r]);
        $display("#####################################################################\n");
        $finish;
     end

     //---------------- Durum mesaji (her 20 us'de bir) ----------------
     // Simulasyonun ilerledigini ve link'in hangi asamada oldugunu gosterir.
     initial begin
        $timeformat(-9, 0, " ns", 0);   // tum %t ciktilari ns cinsinden
        $display("### TLAST TESTI TB'si calisiyor (bu satiri goruyorsaniz yeni TB yuklu)");
        forever begin
           #20000;
           $display("[durum] @%0t  pma_init=%b rst_tx=%b rst_rx=%b", $time, pma_init_r, reset_tx, reset_rx);
           $display("        DUT1(TAY)   : pll_lock=%b gt_reset=%b tx_sys_rst=%b tx_lane_up=%b tx_ch_up=%b | rx_lane_up=%b rx_ch_up=%b",
                    aurora_example_1_i.gt_pll_lock_i, aurora_example_1_i.gt_reset_i, aurora_example_1_i.tx_system_reset_i,
                    tx_lane_up_1_i, tx_channel_up_1_i, rx_lane_up_1_i, rx_channel_up_1_i);
           $display("        DUT2(SIFPGA): pll_lock=%b gt_reset=%b rx_sys_rst=%b rx_lane_up=%b rx_ch_up=%b | tx_lane_up=%b tx_ch_up=%b",
                    aurora_example_2_i.gt_pll_lock_i, aurora_example_2_i.gt_reset_i, aurora_example_2_i.rx_system_reset_i,
                    rx_lane_up_2_i, rx_channel_up_2_i, tx_lane_up_2_i, tx_channel_up_2_i);
        end
     end

 //Abort the simulation when it reaches to max time limit
 initial
 begin
    repeat( 30 )
    #(SIM_MAX_TIME);
    #(SIM_MAX_TIME) $display("\naurora_64b66b_0_TB : @Time : %0t ERROR : Reached max. simulation time limit\n",$time);
    $finish;
 end

 endmodule
