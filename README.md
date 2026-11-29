# Dual-Issue Pipelined RISC-V (RV32) Processor

An end-to-end **RTL-to-Physical Verification** ASIC implementation of a dual-issue pipelined RV32 processor (`rv32_pipelined`) with branch prediction, targeting **TSMC 65nm** (`tcbn65gplus`).

## Key Results & Tools

- **Tools:** Cadence Genus 23.17 (Logic Synthesis), Cadence Innovus 23.17 (Physical Design & Verification)
- **Synthesis (Genus):**
  - **Worst Negative Slack (WNS):** `+396 ps` (0 `max_transition` / `max_capacitance` violations)
  - **Cell Count:** `26,448`
  - **Total Area:** `160,498.185 µm²` (Cell: `110,264.760 µm²`, Net: `50,233.425 µm²`)
- **Physical Design (Innovus):**
  - **Instance Count:** `27,110`
  - **Total Area:** `111,779.280 µm²`
  - **Total Power:** `11.11 mW` (`0.9 V`, `WORST_CASE` view — Internal: `8.39 mW`, Switching: `1.83 mW`, Leakage: `0.90 mW`)

## Repository Structure

- `Verilog/` — RTL Verilog source files (`rv32_pipelined.v`, `branch_predictor.v`, `branch_checker.v`, `decoder.v`, `reg_file.v`, `pc_addr.v`, `instr_mem.v`, `data_mem.v`) and testbenches
- `Synthesis/` — Synthesized gate-level netlist, VCD, and Genus reports (timing, area, power, gates, summary)
- `Physical_Design/` — Post-PnR Verilog netlists, VCD, and Innovus area/power/CTS reports
- `Physical_Verification/` — Geometry, antenna, and connectivity verification reports
- `report_group_47.pdf` — Final project report
