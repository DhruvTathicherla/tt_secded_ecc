![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# SEC-DED Hamming ECC Encoder/Decoder (Tiny Tapeout)

A single-cycle (13,8) extended Hamming error-correcting code block, designed for the Tiny Tapeout shuttle on the SkyWater SKY130 130 nm process. It protects 8-bit data with 5 check bits, corrects any single-bit error and detects any double-bit error. Every encode or decode operation completes in one clock cycle, and the design uses a single clock domain.

- [Project datasheet / documentation](docs/info.md)

## Why ECC

Bits stored in memory can flip because of radiation (soft errors), noise or device ageing. SEC-DED ECC is used in DRAM modules, on-chip SRAM and caches, SSD controllers, and automotive and space electronics (ISO 26262 functional safety) to keep data correct even when a bit flips.

## Features

- (13,8) extended Hamming code: 8 data bits, 4 Hamming parity bits, 1 overall parity bit
- Single Error Correction (SEC) and Double Error Detection (DED)
- Encode and decode modes selected by one pin
- Registered outputs with exactly one clock cycle of latency
- Single clock domain, synchronous active-low reset
- Fits in one Tiny Tapeout tile (1x1)

## Pin map

| Pin         | Direction                          | Function                                   |
|-------------|------------------------------------|--------------------------------------------|
| ui[7:0]     | Input                              | 8-bit data input                           |
| uo[7:0]     | Output                             | Data output (passthrough or corrected)     |
| uio[3:0]    | Output (encode) / Input (decode)   | Hamming check bits P1, P2, P4, P8          |
| uio[4]      | Output (encode) / Input (decode)   | Overall parity bit P0                      |
| uio[5]      | Input                              | MODE: 0 = encode, 1 = decode               |
| uio[6]      | Output                             | SEC: single error detected and corrected   |
| uio[7]      | Output                             | DED: double error detected                 |
| clk         | Input                              | System clock (50 MHz target)               |
| rst_n       | Input                              | Active-low synchronous reset               |

## Architecture

```
            ui_in[7:0]          uio_in[4:0]        uio_in[5] (MODE)
                |                    |                   |
        +-------+--------+   +-------+--------+          |
        |    Encoder     |   |    Decoder     |          |
        | 4 Hamming XOR  |   | syndrome +     |          |
        | trees + overall|   | overall parity |          |
        | parity         |   | + bit-flip     |          |
        +-------+--------+   +---+-------+----+          |
                |                |       |               |
                +------+---------+       | SEC/DED       |
                       |  mode mux  <----+---------------+
                       v
               output registers (posedge clk)
                       |
          uo_out[7:0], uio_out[4:0], uio_out[7:6]
```

## Decode rules

| Syndrome | Overall parity | Result                                       |
|----------|----------------|----------------------------------------------|
| 0        | 0              | No error                                     |
| 1-12     | 1              | Single error at that position, corrected (SEC = 1) |
| 0        | 1              | Error in the overall parity bit only (SEC = 1) |
| non-zero | 0              | Double error, not corrected (DED = 1)        |
| 13-15    | 1              | Uncorrectable error (DED = 1)                |

## Verification

The cocotb testbench (`test/test.py`) checks the design exhaustively against an independent Python golden model:

| Test                         | Cases   |
|------------------------------|---------|
| Reset behaviour              | 1       |
| Encode, all data values      | 256     |
| Decode, no error             | 256     |
| Decode, all single-bit errors| 3,328   |
| Decode, all double-bit errors| 19,968  |
| Encode then decode round trip| 6       |

Run the tests locally:

```
cd test
pip install -r requirements.txt
make
```

The same testbench is also run on the gate-level netlist by the GitHub `gds` workflow.

## Source files

| File               | Description                                        |
|--------------------|----------------------------------------------------|
| `src/project.v`    | Top module `tt_um_rvce_secded_ecc`, pin mapping and output registers |
| `src/secded_ecc.v` | `secded_encoder` and `secded_decoder` modules      |
| `test/test.py`     | Exhaustive cocotb testbench with golden model      |
| `test/tb.v`        | Verilog testbench wrapper                          |

## Tools and flow

Verilog HDL, cocotb with Icarus Verilog for simulation, LibreLane (OpenROAD, Yosys, Magic, KLayout) for RTL-to-GDSII, SkyWater SKY130 PDK, via Tiny Tapeout.

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that makes it easier and cheaper than ever to get digital and analog designs manufactured on a real chip. To learn more, visit https://tinytapeout.com.
