# SimpleRISC ALU project
#   make test   - ALU (new + baseline), divider, full-core program tests
#   make synth  - yosys: ADD/SUB/SLT datapath only, new vs baseline -> results/
#   make wave   - full-core run that also leaves wave.vcd for GTKWave
IV   = iverilog -g2012 -I rtl
BUILD = build
CORE = rtl/simplerisc_top.v rtl/immu.v rtl/alu.v rtl/regfile.v rtl/control_unit.v rtl/imem.v rtl/dmem.v

.PHONY: all test test_alu test_alu_baseline test_div test_core synth wave clean
all: test

$(BUILD):
	mkdir -p $(BUILD) results

test: test_alu test_alu_baseline test_div test_core
	@echo "---- summary ----"; grep -h "PASS [0-9]" results/test_*.log

test_alu: | $(BUILD)
	$(IV) -o $(BUILD)/alu.vvp tb/tb_alu.v rtl/alu.v
	vvp -n $(BUILD)/alu.vvp | tee results/test_alu.log | grep "PASS [0-9]"

test_alu_baseline: | $(BUILD)
	$(IV) -DBASELINE -o $(BUILD)/alu_base.vvp tb/tb_alu.v rtl/alu_baseline.v
	vvp -n $(BUILD)/alu_base.vvp | sed 's/^ALU PASS/ALU(baseline) PASS/' | tee results/test_alu_baseline.log | grep "PASS [0-9]"

test_div: | $(BUILD)
	$(IV) -o $(BUILD)/div.vvp tb/tb_div_iterative.v rtl/div_iterative.v
	vvp -n $(BUILD)/div.vvp | tee results/test_divider.log | grep "PASS [0-9]"

# program.hex is read from the current directory, so run from the repo root
test_core: | $(BUILD)
	$(IV) -o $(BUILD)/core.vvp tb/tb_simplerisc.v $(CORE)
	vvp -n $(BUILD)/core.vvp | tee results/test_core.log | grep "PASS [0-9]"
	@rm -f wave.vcd

wave: | $(BUILD)
	$(IV) -o $(BUILD)/core.vvp tb/tb_simplerisc.v $(CORE)
	vvp -n $(BUILD)/core.vvp
	@echo "Open wave.vcd in GTKWave"

program.hex: program.asm tools/asm.py
	python3 tools/asm.py program.asm program.hex

synth: | $(BUILD)
	yosys -q -l results/synth_addsub_new.log   synth/addsub_new.ys   > /dev/null
	yosys -q -l results/synth_addsub_base.log  synth/addsub_base.ys  > /dev/null
	yosys -q -l results/synth_addsub_behav.log synth/addsub_behav.ys > /dev/null
	@for d in new base behav; do printf "%-6s " $$d; \
	  grep -E "^ +[0-9]+ cells$$" results/synth_addsub_$$d.log | tr -s ' ' | tr '\n' ' '; \
	  grep -o "length=[0-9]*" results/synth_addsub_$$d.log; done

clean:
	rm -rf $(BUILD) wave.vcd
