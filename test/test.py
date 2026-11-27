# SPDX-FileCopyrightText: © 2026 RV College of Engineering
# SPDX-License-Identifier: Apache-2.0
#
# Exhaustive cocotb verification of the SEC-DED (13,8) Hamming ECC codec.
#
# The golden model below is written independently of the RTL: it builds the
# codeword from the generic Hamming position rule (a parity bit at position
# 2^k covers every position whose index has bit k set), so it does not share
# any hand-written XOR equations with the Verilog.

import itertools

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

MODE_ENCODE = 0
MODE_DECODE = 1

DATA_POSITIONS = [3, 5, 6, 7, 9, 10, 11, 12]   # positions of d0..d7
PARITY_POSITIONS = [1, 2, 4, 8]                # positions of p1, p2, p4, p8


# ---------------------------------------------------------------------------
# Golden model
# ---------------------------------------------------------------------------
def build_codeword(data):
    """Return a dict {position: bit} for positions 0..12 (0 = overall parity)."""
    cw = {pos: (data >> i) & 1 for i, pos in enumerate(DATA_POSITIONS)}
    for p in PARITY_POSITIONS:
        cw[p] = 0
        for pos in range(1, 13):
            if pos != p and (pos & p):
                cw[p] ^= cw[pos]
    cw[0] = 0
    for pos in range(1, 13):
        cw[0] ^= cw[pos]
    return cw


def codeword_to_pins(cw):
    """Split a codeword into (data byte, 5-bit check vector {p0,p8,p4,p2,p1})."""
    data = sum(cw[pos] << i for i, pos in enumerate(DATA_POSITIONS))
    check = (cw[1] << 0) | (cw[2] << 1) | (cw[4] << 2) | (cw[8] << 3) | (cw[0] << 4)
    return data, check


def golden_check_bits(data):
    return codeword_to_pins(build_codeword(data))[1]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
async def reset_dut(dut):
    clock = Clock(dut.clk, 1, unit="us")
    cocotb.start_soon(clock.start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def apply(dut, data, check, mode):
    """Drive inputs at a falling edge, let one rising edge capture them
    (single-cycle latency), then sample the registered outputs half a clock
    period later so gate-level cell delays have settled."""
    dut.ui_in.value = data
    dut.uio_in.value = (mode << 5) | check
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    uo = int(dut.uo_out.value)
    uio = int(dut.uio_out.value)
    oe = int(dut.uio_oe.value)
    return uo, uio & 0x1F, (uio >> 6) & 1, (uio >> 7) & 1, oe


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------
@cocotb.test()
async def test_reset(dut):
    """Outputs are cleared while reset is held."""
    await reset_dut(dut)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 0
    dut.ui_in.value = 0xA5
    dut.uio_in.value = 0x00
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    assert int(dut.uo_out.value) == 0, "uo_out not cleared by reset"
    assert int(dut.uio_out.value) == 0, "uio_out not cleared by reset"
    dut.rst_n.value = 1


@cocotb.test()
async def test_encode_all(dut):
    """Encode every possible byte and check the 5 check bits and pin directions."""
    await reset_dut(dut)
    for data in range(256):
        uo, check, sec, ded, oe = await apply(dut, data, 0, MODE_ENCODE)
        exp = golden_check_bits(data)
        assert uo == data, f"encode: data {data:#04x} passthrough got {uo:#04x}"
        assert check == exp, f"encode: data {data:#04x} check {check:#04x} != {exp:#04x}"
        assert sec == 0 and ded == 0, f"encode: flags set for data {data:#04x}"
        assert oe == 0b1101_1111, f"encode: uio_oe {oe:#04x} != 0xdf"
    dut._log.info("Encode: all 256 data values correct")


@cocotb.test()
async def test_decode_no_error(dut):
    """Every valid codeword decodes to the original data with no flags."""
    await reset_dut(dut)
    for data in range(256):
        d, c = codeword_to_pins(build_codeword(data))
        uo, _, sec, ded, oe = await apply(dut, d, c, MODE_DECODE)
        assert uo == data, f"clean decode: {data:#04x} -> {uo:#04x}"
        assert sec == 0 and ded == 0, f"clean decode: false flag for {data:#04x}"
        assert oe == 0b1100_0000, f"decode: uio_oe {oe:#04x} != 0xc0"
    dut._log.info("Decode (no error): all 256 codewords correct")


@cocotb.test()
async def test_decode_single_errors(dut):
    """Every single-bit error in all 13 codeword bits is corrected (256 x 13)."""
    await reset_dut(dut)
    count = 0
    for data in range(256):
        for pos in range(13):
            cw = build_codeword(data)
            cw[pos] ^= 1
            d, c = codeword_to_pins(cw)
            uo, _, sec, ded, _ = await apply(dut, d, c, MODE_DECODE)
            assert uo == data, f"single error pos {pos}, data {data:#04x}: got {uo:#04x}"
            assert sec == 1, f"single error pos {pos}, data {data:#04x}: SEC not set"
            assert ded == 0, f"single error pos {pos}, data {data:#04x}: DED wrongly set"
            count += 1
    dut._log.info(f"Single-bit errors: {count} cases corrected")


@cocotb.test()
async def test_decode_double_errors(dut):
    """Every double-bit error is detected and flagged (256 x 78)."""
    await reset_dut(dut)
    count = 0
    for data in range(256):
        for a, b in itertools.combinations(range(13), 2):
            cw = build_codeword(data)
            cw[a] ^= 1
            cw[b] ^= 1
            d, c = codeword_to_pins(cw)
            _, _, sec, ded, _ = await apply(dut, d, c, MODE_DECODE)
            assert ded == 1, f"double error ({a},{b}), data {data:#04x}: DED not set"
            assert sec == 0, f"double error ({a},{b}), data {data:#04x}: SEC wrongly set"
            count += 1
    dut._log.info(f"Double-bit errors: {count} cases detected")


@cocotb.test()
async def test_mode_switching(dut):
    """Encode a byte, corrupt one bit, decode it back on the next cycle."""
    await reset_dut(dut)
    for data in (0x00, 0xFF, 0x5A, 0xA5, 0x3C, 0x81):
        uo, check, _, _, _ = await apply(dut, data, 0, MODE_ENCODE)
        assert uo == data
        corrupted = data ^ 0x10
        uo, _, sec, ded, _ = await apply(dut, corrupted, check, MODE_DECODE)
        assert uo == data and sec == 1 and ded == 0, (
            f"round trip failed for {data:#04x}: got {uo:#04x} sec={sec} ded={ded}"
        )
