# 10WH benchmarks

A throwaway branch, never merged. Dispatching CI on it builds the tests optimized and runs the suites named by the regex in `bench/filter`, with `AWAAZ_BENCH=1`. Every line a test prints that starts with `BENCH` lands in the run's summary step.
