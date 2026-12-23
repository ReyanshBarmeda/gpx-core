# Short aliases for the CI scripts.

lint:
	bash ci/lint.sh

sim:
	bash ci/sim.sh

formal:
	bash ci/formal.sh

host:
	bash ci/host.sh

clean:
	rm -rf tb/cocotb/sim_build tb/cocotb/__pycache__ host/build fifo_sync round_robin_arb skid_buffer axi_lite_slave
