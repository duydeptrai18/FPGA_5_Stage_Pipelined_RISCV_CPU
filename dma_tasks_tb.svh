task automatic check_ar_state(input logic [2:0] expected);
    if (dma_dut.ar_state !== expected) begin
        errors++;
        $display("FAIL %m: ar_state expected %b, got %b",
                 expected, dma_dut.ar_state);
    end else begin
        $display("PASS %m: ar_state = %b", dma_dut.ar_state);
    end
endtask

task automatic check_ar_next_state(input logic [2:0] expected);
    if (dma_dut.ar_next_state !== expected) begin
        errors++;
        $display("FAIL %m: ar_next_state expected %b, got %b",
                 expected, dma_dut.ar_next_state);
    end else begin
        $display("PASS %m: ar_next_state = %b", dma_dut.ar_next_state);
    end
endtask

task automatic check_r_state(input logic [1:0] expected);
    if (dma_dut.r_state !== expected) begin
        errors++;
        $display("FAIL %m: r_state expected %b, got %b",
                 expected, dma_dut.r_state);
    end else begin
        $display("PASS %m: r_state = %b", dma_dut.r_state);
    end
endtask

task automatic check_w_state(input logic [1:0] expected);
    if (dma_dut.w_state !== expected) begin
        errors++;
        $display("FAIL %m: w_state expected %b, got %b",
                 expected, dma_dut.w_state);
    end else begin
        $display("PASS %m: w_state = %b", dma_dut.w_state);
    end
endtask

task automatic check_fifo_rrdata_memory(
    input int unsigned memory_index,
    input logic [DATA_WIDTH-1:0] expected
);
    logic [DATA_WIDTH-1:0] actual;

    actual = dma_dut.fifo_rrdata_unit.memory[memory_index];

    if (actual !== expected) begin
        errors++;
        $display("FAIL %m: cycle:%0d, memory[%0d] expected 0x%0h, got 0x%0h",
                 cycle_count, memory_index, expected, actual);
    end else begin
        $display("PASS %m: cycle:%0d, memory[%0d] = 0x%0h", cycle_count, memory_index, actual);
    end
endtask

task automatic check_m_axi_arvalid(input logic expected);
    if (m_axi_arvalid !== expected) begin
        errors++;
        $display("FAIL %m: m_axi_arvalid expected %b, got %b",
                 expected, m_axi_arvalid);
    end else begin
        $display("PASS %m: m_axi_arvalid = %b", m_axi_arvalid);
    end
endtask

task automatic check_num_ar_accepted(
    input logic [MAX_BURST_WIDTH-1:0] expected
);
    if (dma_dut.num_ar_accepted !== expected) begin
        errors++;
        $display("FAIL %m: num_ar_accepted expected %0d, got %0d",
                 expected, dma_dut.num_ar_accepted);
    end else begin
        $display("PASS %m: num_ar_accepted = %0d",
                 dma_dut.num_ar_accepted);
    end
endtask

task automatic check_cpu_cmd_ready(input logic expected);
    if (cpu_cmd_ready !== expected) begin
        errors++;
        $display("FAIL %m: cpu_cmd_ready expected %b, got %b",
                 expected, cpu_cmd_ready);
    end else begin
        $display("PASS %m: cpu_cmd_ready = %b", cpu_cmd_ready);
    end
endtask

task automatic check_fifo_arrequest_empty(input logic expected);
    if (dma_dut.fifo_arrequest_empty !== expected) begin
        errors++;
        $display("FAIL %m: fifo_arrequest_empty expected %b, got %b",
                 expected, dma_dut.fifo_arrequest_empty);
    end else begin
        $display("PASS %m: fifo_arrequest_empty = %b",
                 dma_dut.fifo_arrequest_empty);
    end
endtask

task automatic check_rdata_beat_counter(input logic [7:0] expected);
    if (dma_dut.rdata_beat_counter !== expected) begin
        errors++;
        $display("FAIL %m: rdata_beat_counter expected %0d, got %0d",
                 expected, dma_dut.rdata_beat_counter);
    end else begin
        $display("PASS %m: rdata_beat_counter = %0d",
                 dma_dut.rdata_beat_counter);
    end
endtask

task automatic check_arrequest_current_len(input logic [7:0] expected);
    if (dma_dut.arrequest_current.len !== expected) begin
        errors++;
        $display("FAIL %m: arrequest_current.len expected %0d, got %0d",
                 expected, dma_dut.arrequest_current.len);
    end else begin
        $display("PASS %m: arrequest_current.len = %0d",
                 dma_dut.arrequest_current.len);
    end
endtask