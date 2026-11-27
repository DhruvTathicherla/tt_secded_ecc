/*
 * Copyright (c) 2026 RV College of Engineering
 * SPDX-License-Identifier: Apache-2.0
 *
 * tt_um_rvce_secded_ecc
 * Single-cycle SEC-DED (13,8) Hamming ECC encoder/decoder for Tiny Tapeout.
 *
 * Pin map
 *   ui_in[7:0]   : 8-bit data input
 *   uio[4:0]     : check bits  (outputs in ENCODE mode, inputs in DECODE mode)
 *   uio[5]       : MODE input  (0 = encode, 1 = decode)
 *   uio[6]       : SEC output  (single error detected and corrected)
 *   uio[7]       : DED output  (double error detected, data not corrected)
 *   uo_out[7:0]  : data output (encode: data passed through, decode: corrected data)
 *
 * All outputs are registered on the rising edge of clk, so every encode or
 * decode operation completes in exactly one clock cycle. Single clock domain.
 */

`default_nettype none

module tt_um_rvce_secded_ecc (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  wire       mode_decode = uio_in[5];
  wire [7:0] data_in     = ui_in;
  wire [4:0] check_in    = uio_in[4:0];

  // ---------------- Encoder ----------------
  wire [4:0] enc_check;

  secded_encoder u_enc (
      .data (data_in),
      .check(enc_check)
  );

  // ---------------- Decoder ----------------
  wire [7:0] dec_data;
  wire [3:0] dec_syndrome;
  wire       dec_sec;
  wire       dec_ded;

  secded_decoder u_dec (
      .data_in (data_in),
      .check_in(check_in),
      .data_out(dec_data),
      .syndrome(dec_syndrome),
      .sec     (dec_sec),
      .ded     (dec_ded)
  );

  // ---------------- Output registers (1 clock cycle latency) ----------------
  reg [7:0] data_q;
  reg [4:0] check_q;
  reg       sec_q;
  reg       ded_q;

  always @(posedge clk) begin
    if (!rst_n) begin
      data_q  <= 8'd0;
      check_q <= 5'd0;
      sec_q   <= 1'b0;
      ded_q   <= 1'b0;
    end else if (mode_decode) begin
      data_q  <= dec_data;
      check_q <= 5'd0;
      sec_q   <= dec_sec;
      ded_q   <= dec_ded;
    end else begin
      data_q  <= data_in;
      check_q <= enc_check;
      sec_q   <= 1'b0;
      ded_q   <= 1'b0;
    end
  end

  // ---------------- Pin assignments ----------------
  assign uo_out  = data_q;
  assign uio_out = {ded_q, sec_q, 1'b0, check_q};

  // uio[7:6] always outputs, uio[5] always input,
  // uio[4:0] outputs in encode mode and inputs in decode mode
  assign uio_oe  = {2'b11, 1'b0, {5{~mode_decode}}};

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, uio_in[7:6], dec_syndrome, 1'b0};

endmodule
