/*
 * Copyright (c) 2026 RV College of Engineering
 * SPDX-License-Identifier: Apache-2.0
 *
 * secded_ecc.v
 * Combinational SEC-DED (13,8) extended Hamming encoder and decoder.
 *
 * Codeword bit positions (classic Hamming numbering, 1..12) plus overall parity:
 *
 *   pos :  1   2   3   4   5   6   7   8   9   10  11  12   | overall
 *   bit :  p1  p2  d0  p4  d1  d2  d3  p8  d4  d5  d6  d7   | p0
 *
 *   p1 covers positions with bit0 set : 3,5,7,9,11  -> d0 d1 d3 d4 d6
 *   p2 covers positions with bit1 set : 3,6,7,10,11 -> d0 d2 d3 d5 d6
 *   p4 covers positions with bit2 set : 5,6,7,12    -> d1 d2 d3 d7
 *   p8 covers positions with bit3 set : 9,10,11,12  -> d4 d5 d6 d7
 *   p0 = XOR of all 12 bits above (even overall parity)
 *
 * Check-bit vector ordering used everywhere in this design:
 *   check[0] = p1, check[1] = p2, check[2] = p4, check[3] = p8, check[4] = p0
 */

`default_nettype none

// ---------------------------------------------------------------------------
// Encoder: 8 data bits -> 5 check bits
// ---------------------------------------------------------------------------
module secded_encoder (
    input  wire [7:0] data,
    output wire [4:0] check
);

  wire p1 = data[0] ^ data[1] ^ data[3] ^ data[4] ^ data[6];
  wire p2 = data[0] ^ data[2] ^ data[3] ^ data[5] ^ data[6];
  wire p4 = data[1] ^ data[2] ^ data[3] ^ data[7];
  wire p8 = data[4] ^ data[5] ^ data[6] ^ data[7];
  wire p0 = (^data) ^ p1 ^ p2 ^ p4 ^ p8;

  assign check = {p0, p8, p4, p2, p1};

endmodule

// ---------------------------------------------------------------------------
// Decoder: 8 received data bits + 5 received check bits
//          -> corrected data, single-error-corrected flag, double-error flag
// ---------------------------------------------------------------------------
module secded_decoder (
    input  wire [7:0] data_in,
    input  wire [4:0] check_in,
    output reg  [7:0] data_out,
    output wire [3:0] syndrome,
    output wire       sec,       // single-bit error detected and corrected
    output wire       ded        // double-bit (uncorrectable) error detected
);

  // Recompute the Hamming parity over the received bits
  wire s1 = check_in[0] ^ data_in[0] ^ data_in[1] ^ data_in[3] ^ data_in[4] ^ data_in[6];
  wire s2 = check_in[1] ^ data_in[0] ^ data_in[2] ^ data_in[3] ^ data_in[5] ^ data_in[6];
  wire s4 = check_in[2] ^ data_in[1] ^ data_in[2] ^ data_in[3] ^ data_in[7];
  wire s8 = check_in[3] ^ data_in[4] ^ data_in[5] ^ data_in[6] ^ data_in[7];

  assign syndrome = {s8, s4, s2, s1};

  // Overall parity of all 13 received bits (0 for a valid codeword)
  wire overall = (^data_in) ^ (^check_in);

  // A syndrome above 12 cannot come from a single error
  wire syn_valid = (syndrome <= 4'd12);

  assign sec = overall & syn_valid;
  assign ded = (~overall & (syndrome != 4'd0)) | (overall & ~syn_valid);

  // Flip the data bit that the syndrome points to (only for a single error).
  // Syndromes 1, 2, 4, 8 point at check bits and 0 (with overall = 1) points
  // at p0, so in those cases the data is already correct.
  reg [7:0] flip;
  always @(*) begin
    case (syndrome)
      4'd3:    flip = 8'b0000_0001;  // d0
      4'd5:    flip = 8'b0000_0010;  // d1
      4'd6:    flip = 8'b0000_0100;  // d2
      4'd7:    flip = 8'b0000_1000;  // d3
      4'd9:    flip = 8'b0001_0000;  // d4
      4'd10:   flip = 8'b0010_0000;  // d5
      4'd11:   flip = 8'b0100_0000;  // d6
      4'd12:   flip = 8'b1000_0000;  // d7
      default: flip = 8'b0000_0000;
    endcase
    data_out = sec ? (data_in ^ flip) : data_in;
  end

endmodule
