# Mutation testing of the interconnect testbench

The testbench was checked by mutation: a small change of the RTL (a mutant) must make at least one
scenario fail. Each scenario was run alone.

## Table of Contents

1. [Mutants of the interconnect](#mutants-of-the-interconnect)
2. [Mutant of the aborted transfer](#mutant-of-the-aborted-transfer)
3. [Mutants of the response selection](#mutants-of-the-response-selection)
4. [Mutants of the clock domain crossing](#mutants-of-the-clock-domain-crossing)

## Mutants of the interconnect

31 mutants, all killed:

- arbiter: priority, round-robin pointer, bus release, reset of `busy`, clock enable;
- request gated by the grant, `ready` given to the granted master only;
- address decoders, local address, `re`;
- response merge, responses forced to 0 for the targets not selected;
- default slave;
- `sbi_pipe`: states, registers, enable of each stage.

## Mutant of the aborted transfer

An `sbi_pipe` that gives the response of an aborted transfer to the next one is killed by
`sim_pipe` and `sim_pipeout_abort_next`.

## Mutants of the response selection

7 mutants of the selection by the address (version 1.4.2), all killed by `sim_soc_default_slave`,
`sim_soc_exhaustive`, `sim_basic` and `sim_one_hot`: `ready` or `rdata` of a target not selected
not forced to 0, default slave always or never selected (internal and external), request not gated
by `cs`.

## Mutants of the clock domain crossing

14 mutants of `sbi_cdc` (version 1.6.0), all killed by the `sim_cdc_*` targets:

- a request started without waiting for `idle`, changed during the access, or cleared by the reset;
- the response of an aborted access given, or the next one dropped;
- `done` set too early or released too early, wait states of the target ignored;
- the read data stored outside `ready`, a wrong address;
- a register of a side without reset.
