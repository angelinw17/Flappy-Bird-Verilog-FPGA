module Flappy_bird(
  output reg [7:0]DATA_R,DATA_G,DATA_B,              // 8 bits each: RGB data for 8x8 LED matrix rows (active-low style in your patterns)
  output reg[3:0] COMM,                               // 4 bits: row/column select (scanning control for the matrix)
  input CLK,player1,restart,mode,                     // CLK=board clock, player1=jump button, restart=reset button, mode=hard/easy
  output reg[1:0] com,                                // 2 bits: select which 7-seg digit is active (multiplexing)
  output reg [3:0]A_count,                            // 0-9: timer units digit
  output reg [3:0]A_count2,                           // 0-6: timer tens digit (0..6 => up to 60-ish)
  output reg a,b,c,d,e,f,g,                           // 7-segment segment pins
  output reg beep                                     // buzzer output
);                                                    // end port list

// -------------------- BIRD INITIAL POSITION --------------------
reg [7:0] bird[7:0];                                  // bird[0..7] = 8 rows, each row is 8 bits (pixels)
initial begin                                          // initial runs once in simulation; on FPGA becomes "power-up init" (sometimes supported, sometimes not)
  bird[0]=8'b11111111;                                 // 1 means OFF (looks like active-low LED logic)
  bird[1]=8'b11111111;
  bird[2]=8'b11111111;
  bird[3]=8'b11111111;
  bird[4]=8'b11111111;
  bird[5]=8'b11111111;
  bird[6]=8'b11101111;                                 // one pixel ON at row 6, column "place"=4 (because bit4 is 0)
  bird[7]=8'b11111111;
end

integer place=4;                                       // bird vertical position index (0 top .. 7 bottom). NOTE: integer is synthesis-iffy; reg [2:0] is safer.

// -------------------- PIPE INITIAL POSITION --------------------
reg [7:0] pip_1[7:0];                                  // pip_1[0..7] = pipe pixels on 8 rows (same format as bird)
initial begin
  pip_1[0]=8'b00111000;                                // top part of pipe (0 bits = ON pixels)
  pip_1[1]=8'b00111000;
  pip_1[2]=8'b11111111;                                // empty space (all off)
  pip_1[3]=8'b11111111;
  pip_1[4]=8'b11111111;
  pip_1[5]=8'b11111111;
  pip_1[6]=8'b11111111;
  pip_1[7]=8'b11111111;
end
integer pip_place=0;                                   // how far the pipe has shifted (used for movement)

// -------------------- PIPE PATTERN LIBRARY (DIFFERENT PIPE SHAPES) --------------------
reg [7:0]pip_2=8'b01110000;                            // different pipe "openings"/shapes for variety
reg [7:0]pip_3=8'b11100000;
reg [7:0]pip_4=8'b00001110;
reg [7:0]pip_5=8'b00000111;
reg [7:0]pip_6=8'b00011100;
reg [7:0]pip_7=8'b01111110;
reg [7:0]pip_8=8'b11001110;
reg [7:0]pip_9=8'b11111000;

integer pip_flag=0;                                    // which pattern to use next (0..7)

// -------------------- CLOCK DIVIDERS --------------------
reg [2:0]cnt_r;                                        // row-scan counter for 8x8 display (0..7)

divfreq  F0(CLK,CLK_div);                              // CLK_div: slow clock for bird + pipe movement (game tick)
divfreq2 F2(CLK,CLK_div2);                             // CLK_div2: fast refresh clock for LED scanning + 7seg multiplex
divfreq3 F3(CLK,CLK_div3);                             // CLK_div3: timer clock (about 1 second-ish)

// -------------------- INITIAL OUTPUT STATE --------------------
initial begin                                          // sets startup outputs
  DATA_R=8'b11111111;                                  // red layer initially all OFF
  DATA_G=8'b11111111;                                  // green layer initially all OFF
  DATA_B=8'b11111111;                                  // blue layer initially all OFF (background)
  COMM=4'b100;                                         // initial scan line select (later overridden)
  com=2'b01;                                           // start displaying units digit first (multiplex)
  A_count <= 4'b0000;                                  // timer units = 0
  A_count2 <= 4'b0000;                                 // timer tens = 0
  beep=1'b0;                                           // buzzer off
end

// -------------------- TIMER LOGIC (COUNTS UP) --------------------
always @(posedge CLK_div3)                             // every timer tick (CLK_div3 toggles slowly)
  if ((bird[6][place]==1'b0 && pip_1[6][place]==1'b0 && (~restart))) begin
    // stop timer when bird hit the pipe:
    // collision check: bird pixel at (row6, col=place) is ON (0) AND pipe pixel same place is also ON (0)
    // (~restart) means only stop if you are NOT restarting
  end
  else if (A_count2==4'b0110 && restart) begin          // if tens==6 AND you press restart
    A_count <= 4'b0000;                                // reset timer units
    A_count2 <= 4'b0000;                               // reset timer tens
  end
  else if (A_count2==4'b0110) begin
    // if tens==6 (60-ish seconds) and you don't restart -> freeze timer here
  end
  else begin
    if (restart) begin                                 // restart button resets timer any time
      A_count <= 4'b0000;
      A_count2 <= 4'b0000;
    end
    else if (A_count==4'b1001) begin                    // if units digit reached 9
      A_count<=4'b0000;                                // wrap units back to 0
      A_count2<=A_count2+ 1'b1;                        // tens digit increments by 1
    end
    else A_count <= A_count + 1'b1;                    // otherwise units digit increments
  end

// -------------------- GAME LOGIC (MOVEMENT + COLLISION + RESET) --------------------
always @(posedge CLK_div) begin                        // game tick (bird falls / pipe moves / handle reset)
  if (bird[6][place]==1'b0 && pip_1[6][place]==1'b0 && (~restart)) begin
    DATA_B=8'b10101010;                                // collision -> change blue layer pattern (visual effect)
    beep=1'b1;                                         // collision -> beep on
  end
  else if (A_count2==4'b0110&& (~restart)) begin
    DATA_B=8'b00000000;                                // win condition -> turn blue fully ON? (since 0 = ON)
  end
  else begin
    beep=1'b0;                                         // normal: no beep
    DATA_B=8'b11111111;                                // normal: blue background OFF (or "clear")

    // ---------- restart all ----------
    if (restart) begin                                 // if restart pressed, reset game state
      place=4;                                         // bird position back to middle
      pip_place=0;                                     // pipe shift back to beginning

      // pipe reset
      pip_1[0]=pip_3;                                  // set top pipe pattern to pip_3
      pip_1[1]=pip_3;
      pip_1[2]=8'b11111111;
      pip_1[3]=8'b11111111;
      pip_1[4]=8'b11111111;
      pip_1[5]=8'b11111111;
      pip_1[6]=8'b11111111;
      pip_1[7]=8'b11111111;

      // bird reset
      bird[6]=8'b11101111;                             // bird pixel resets to column 4 in row 6

      // mode selection: adjust difficulty by changing pipe patterns
      if (mode) begin                                  // hardmode
        pip_2=8'b00110000;                              // narrower openings / harsher shapes
        pip_3=8'b01100000;
        pip_4=8'b11000011;
        pip_5=8'b00000011;
        pip_6=8'b00011000;
        pip_7=8'b11001100;
        pip_8=8'b10000110;
        pip_9=8'b10000001;
      end
      else begin                                       // easy mode
        pip_2=8'b01110000;
        pip_3=8'b11100000;
        pip_4=8'b00001110;
        pip_5=8'b00000111;
        pip_6=8'b00011100;
        pip_7=8'b01111110;
        pip_8=8'b00011110;
        pip_9=8'b11111000;
      end
    end

    // ---------- bird movement ----------
    if (player1) begin                                 // jump button pressed
      if (place!=0) begin                              // not at the top yet
        bird[6][place]   = 1'b1;                       // clear current pixel (set OFF)
        bird[6][place-1] = 1'b0;                       // set pixel above ON
        place=place-1;                                 // move position index up
      end
    end
    else begin                                         // no button: gravity (bird goes down)
      if (place!=7) begin                              // not at bottom yet
        bird[6][place]   = 1'b1;                       // clear current pixel
        bird[6][place+1] = 1'b0;                       // set pixel below ON
        place=place+1;                                 // move down
      end
    end

    // ---------- pipe movement ----------
    if (pip_place!=6) begin                            // if pipe hasn’t reached far end yet
      pip_1[pip_place+2]=pip_1[pip_place];             // shift a pipe segment two columns (?) by copying row pattern
      pip_1[pip_place]=8'b11111111;                    // clear old position (empty)
      pip_place=pip_place+1;                           // advance shift index
    end
    else begin                                         // pipe reached end -> spawn a new pipe
      pip_1[6]=8'b11111111;                            // clear last two
      pip_1[7]=8'b11111111;

      if (pip_flag==8) pip_flag=1;                     // wrap pattern index (note: this skips 0 sometimes; kinda weird but ok)

      if(pip_flag==0) begin                            // choose next pipe shape based on pip_flag
        pip_1[0]=pip_2;
        pip_1[1]=pip_2;
      end
      if(pip_flag==1) begin
        pip_1[0]=pip_3;
        pip_1[1]=pip_3;
      end
      if(pip_flag==2) begin
        pip_1[0]=pip_4;
        pip_1[1]=pip_4;
      end
      if(pip_flag==3) begin
        pip_1[0]=pip_5;
        pip_1[1]=pip_5;
      end
      if(pip_flag==4) begin
        pip_1[0]=pip_6;
        pip_1[1]=pip_6;
      end
      if(pip_flag==5) begin
        pip_1[0]=pip_7;
        pip_1[1]=pip_7;
      end
      if(pip_flag==6) begin
        pip_1[0]=pip_8;
        pip_1[1]=pip_8;
      end
      if(pip_flag==7) begin
        pip_1[0]=pip_9;
        pip_1[1]=pip_9;
      end

      pip_flag=pip_flag+1;                             // next pipe style next time
      pip_place=0;                                     // reset shift index
    end
  end
end

// -------------------- DISPLAY REFRESH (8x8 SCAN + 7-SEG MULTIPLEX) --------------------
always @(posedge CLK_div2) begin                       // fast refresh for flicker-free display
  com=~com;                                            // toggle active 7-seg digit each refresh tick

  // LED matrix scanning
  cnt_r<= cnt_r+1'b1;                                  // scan row counter increments 0..7
  COMM<={1'b1,cnt_r};                                  // drive COMM using cnt_r (selects which row/column is active)

  if (cnt_r==3'b000) begin DATA_R<=bird[7]; DATA_G<=pip_1[7]; end  // row 7: red shows bird row, green shows pipe row
  if (cnt_r==3'b001) begin DATA_R<=bird[6]; DATA_G<=pip_1[6]; end  // row 6
  if (cnt_r==3'b010) begin DATA_R<=bird[5]; DATA_G<=pip_1[5]; end
  if (cnt_r==3'b011) begin DATA_R<=bird[4]; DATA_G<=pip_1[4]; end
  if (cnt_r==3'b100) begin DATA_R<=bird[3]; DATA_G<=pip_1[3]; end
  if (cnt_r==3'b101) begin DATA_R<=bird[2]; DATA_G<=pip_1[2]; end
  if (cnt_r==3'b110) begin DATA_R<=bird[1]; DATA_G<=pip_1[1]; end
  if (cnt_r==3'b111) begin DATA_R<=bird[0]; DATA_G<=pip_1[0]; end  // row 0

  // timer display (7-seg)
  if (com==2'b01) begin                                // if digit select says "units"
    case ({A_count[3],A_count[2],A_count[1],A_count[0]})// decode the 4-bit value into 7 segments
      4'b0000:{a,b,c,d,e,f,g}=7'b0000001;              // display 0
      4'b0001:{a,b,c,d,e,f,g}=7'b1001111;              // display 1
      4'b0010:{a,b,c,d,e,f,g}=7'b0010010;              // display 2
      4'b0011:{a,b,c,d,e,f,g}=7'b0000110;              // display 3
      4'b0100:{a,b,c,d,e,f,g}=7'b1001100;              // display 4
      4'b0101:{a,b,c,d,e,f,g}=7'b0100100;              // display 5
      4'b0110:{a,b,c,d,e,f,g}=7'b0100000;              // display 6
      4'b0111:{a,b,c,d,e,f,g}=7'b0001111;              // display 7
      4'b1000:{a,b,c,d,e,f,g}=7'b0000000;              // display 8
      4'b1001:{a,b,c,d,e,f,g}=7'b0000100;              // display 9
      default:{a,b,c,d,e,f,g}=7'b1111111;              // blank/error
    endcase
  end
  else begin                                           // else show tens digit
    case ({A_count2[3],A_count2[2],A_count2[1],A_count2[0]})
      4'b0000:{a,b,c,d,e,f,g}=7'b0000001;
      4'b0001:{a,b,c,d,e,f,g}=7'b1001111;
      4'b0010:{a,b,c,d,e,f,g}=7'b0010010;
      4'b0011:{a,b,c,d,e,f,g}=7'b0000110;
      4'b0100:{a,b,c,d,e,f,g}=7'b1001100;
      4'b0101:{a,b,c,d,e,f,g}=7'b0100100;
      4'b0110:{a,b,c,d,e,f,g}=7'b0100000;
      4'b0111:{a,b,c,d,e,f,g}=7'b0001111;
      4'b1000:{a,b,c,d,e,f,g}=7'b0000000;
      4'b1001:{a,b,c,d,e,f,g}=7'b0000100;
      default:{a,b,c,d,e,f,g}=7'b1111111;
    endcase
  end
end

endmodule

// ============================================================================
// CLOCK DIVIDER 1: bird + pipe movement speed
// ============================================================================
module divfreq(input clk,output reg clk_div);          // generates slower clk_div from clk
  reg [24:0] count=25'b0;                              // counter for dividing frequency
  always @(posedge clk) begin                          // every main clock edge
    if(count>25000000/2) begin                         // when count reaches threshold (assumes 25MHz clock!)
      count <=25'b0;                                   // reset counter
      clk_div<=~clk_div;                               // toggle output clock (so full period is ~2*threshold)
    end
    else
      count<=count+1'b1;                               // keep counting
  end
endmodule

// ============================================================================
// CLOCK DIVIDER 2: refresh rate for display scanning
// ============================================================================
module divfreq2(input clk,output reg clk_div2);
  reg [24:0] count=25'b0;                              // counter for refresh divider
  always @(posedge clk) begin
    if(count>25000) begin                              // smaller threshold => much faster toggle => good for scanning LEDs
      count <=25'b0;
      clk_div2<=~clk_div2;
    end
    else
      count<=count+1'b1;
  end
endmodule

// ============================================================================
// CLOCK DIVIDER 3: timer tick
// ============================================================================
module divfreq3(input CLK, output reg CLK_div3);
  reg[24:0] Count =25'b0;                              // timer counter
  always @(posedge CLK) begin
    if (Count>25000000) begin                          // threshold again assumes ~25MHz clock
      Count <= 25'b0;
      CLK_div3 <= ~CLK_div3;                           // toggles output -> timer tick speed depends on this toggle
    end
    else
      Count <= Count + 1'b1;
  end
endmodule
