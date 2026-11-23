// Include inside the DMA testbench module, after its signal declarations.
// Each task samples immediately. Call it after the DUT's outputs settle.
// Declare and initialize an integer errors in the testbench.
// Every check prints its result. A mismatch increments errors.

task check_dma_memory_request_valid;
    input expected;
    begin
        if (dma_dut.dma_memory_request_valid !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_request_valid expected %b, got %b",
                     expected, dma_dut.dma_memory_request_valid);
        end else begin
            $display("PASS %m: dma_memory_request_valid = %b",
                     dma_dut.dma_memory_request_valid);
        end
    end
endtask

task check_dma_memory_request;
    input [1:0] expected;
    begin
        if (dma_dut.dma_memory_request !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_request expected 0x%0h, got 0x%0h",
                     expected, dma_dut.dma_memory_request);
        end else begin
            $display("PASS %m: dma_memory_request = 0x%0h",
                     dma_dut.dma_memory_request);
        end
    end
endtask

task check_dma_memory_start_address;
    input [9:0] expected;
    begin
        if (dma_dut.dma_memory_start_address !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_start_address expected 0x%0h, got 0x%0h",
                     expected, dma_dut.dma_memory_start_address);
        end else begin
            $display("PASS %m: dma_memory_start_address = 0x%0h",
                     dma_dut.dma_memory_start_address);
        end
    end
endtask

task check_dma_memory_beat_count;
    input [3:0] expected;
    begin
        if (dma_dut.dma_memory_beat_count !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_beat_count expected 0x%0h, got 0x%0h",
                     expected, dma_dut.dma_memory_beat_count);
        end else begin
            $display("PASS %m: dma_memory_beat_count = 0x%0h",
                     dma_dut.dma_memory_beat_count);
        end
    end
endtask

task check_dma_memory_write_data;
    input [31:0] expected;
    begin
        if (dma_dut.dma_memory_write_data !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_write_data expected 0x%0h, got 0x%0h",
                     expected, dma_dut.dma_memory_write_data);
        end else begin
            $display("PASS %m: dma_memory_write_data = 0x%0h",
                     dma_dut.dma_memory_write_data);
        end
    end
endtask

task check_dma_memory_write_data_valid;
    input expected;
    begin
        if (dma_dut.dma_memory_write_data_valid !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_write_data_valid expected %b, got %b",
                     expected, dma_dut.dma_memory_write_data_valid);
        end else begin
            $display("PASS %m: dma_memory_write_data_valid = %b",
                     dma_dut.dma_memory_write_data_valid);
        end
    end
endtask

task check_dma_memory_write_ready;
    input expected;
    begin
        if (dma_memory_write_ready !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_write_ready expected %b, got %b",
                     expected, dma_memory_write_ready);
        end else begin
            $display("PASS %m: dma_memory_write_ready = %b",
                     dma_memory_write_ready);
        end
    end
endtask

task check_dma_cpu_command_ready;
    input expected;
    begin
        if (dma_cpu_command_ready !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_cpu_command_ready expected 0x%0h, got 0x%0h",
                     expected, dma_cpu_command_ready);
        end else begin
            $display("PASS %m: dma_cpu_command_ready = 0x%0h", dma_cpu_command_ready);
        end
    end
endtask

task check_dma_memory_read_data_ready;
    input expected;
    begin
        if (dma_memory_read_data_ready !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_memory_read_data_ready expected 0x%0h, got 0x%0h",
                     expected, dma_memory_read_data_ready);
        end else begin
            $display("PASS %m: dma_memory_read_data_ready = 0x%0h", dma_memory_read_data_ready);
        end
    end
endtask

task check_dma_counter_beat;
    input [3:0] expected;
    begin
        if (dma_dut.counter_beat !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: counter_beat expected 0x%0h, got 0x%0h",
                     expected, dma_dut.counter_beat);
        end else begin
            $display("PASS %m: counter_beat = 0x%0h", dma_dut.counter_beat);
        end
    end
endtask

task check_dma_state;
    input [2:0] expected;
    begin
        if (dma_dut.dma_state !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: dma_state expected 0x%0h, got 0x%0h",
                     expected, dma_dut.dma_state);
        end else begin
            $display("PASS %m: dma_state = 0x%0h", dma_dut.dma_state);
        end
    end
endtask

task check_dma_memory;
    input [3:0]  memory_index;
    input [31:0] expected;
    begin
        if (dma_dut.memory[memory_index] !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory[%0d] expected 0x%08h, got 0x%08h",
                     memory_index, expected, dma_dut.memory[memory_index]);
        end else begin
            $display("PASS %m: memory[%0d] = 0x%08h",
                     memory_index, dma_dut.memory[memory_index]);
        end
    end
endtask

// Slow DMA data memory checks
task check_memory_dma_ready;
    input expected;
    begin
        if (memory_dma_ready !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory_dma_ready expected %b, got %b",
                     expected, memory_dma_ready);
        end else begin
            $display("PASS %m: memory_dma_ready = %b", memory_dma_ready);
        end
    end
endtask

task check_memory_dma_valid;
    input expected;
    begin
        if (memory_dma_valid !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory_dma_valid expected %b, got %b",
                     expected, memory_dma_valid);
        end else begin
            $display("PASS %m: memory_dma_valid = %b", memory_dma_valid);
        end
    end
endtask

task check_memory_dma_write_ready;
    input expected;
    begin
        if (memory_dma_write_ready !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory_dma_write_ready expected %b, got %b",
                     expected, memory_dma_write_ready);
        end else begin
            $display("PASS %m: memory_dma_write_ready = %b", memory_dma_write_ready);
        end
    end
endtask

task check_memory_dma_read_data;
    input [31:0] expected;
    begin
        if (memory_dma_read_data !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory_dma_read_data expected 0x%08h, got 0x%08h",
                     expected, memory_dma_read_data);
        end else begin
            $display("PASS %m: memory_dma_read_data = 0x%08h", memory_dma_read_data);
        end
    end
endtask

task check_temp_write_data;
    input [31:0] expected;
    begin
        if (slow_dma_data_memory_dut.temp_write_data !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: temp_write_data expected 0x%08h, got 0x%08h",
                     expected, slow_dma_data_memory_dut.temp_write_data);
        end else begin
            $display("PASS %m: temp_write_data = 0x%08h",
                     slow_dma_data_memory_dut.temp_write_data);
        end
    end
endtask

task check_memory_counter_beat;
    input [3:0] expected;
    begin
        if (slow_dma_data_memory_dut.memory_counter_beat !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory_counter_beat expected %0d, got %0d",
                     expected, slow_dma_data_memory_dut.memory_counter_beat);
        end else begin
            $display("PASS %m: memory_counter_beat = %0d",
                     slow_dma_data_memory_dut.memory_counter_beat);
        end
    end
endtask

task check_memory_state;
    input [1:0] expected;
    begin
        if (slow_dma_data_memory_dut.memory_state !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory_state expected %b, got %b",
                     expected, slow_dma_data_memory_dut.memory_state);
        end else begin
            $display("PASS %m: memory_state = %b",
                     slow_dma_data_memory_dut.memory_state);
        end
    end
endtask

task check_temp_address;
    input [9:0] expected;
    begin
        if (slow_dma_data_memory_dut.temp_address !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: temp_address expected 0x%03h, got 0x%03h",
                     expected, slow_dma_data_memory_dut.temp_address);
        end else begin
            $display("PASS %m: temp_address = 0x%03h",
                     slow_dma_data_memory_dut.temp_address);
        end
    end
endtask

task check_memory_counter;
    input [2:0] expected;
    begin
        if (slow_dma_data_memory_dut.counter !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: counter expected %0d, got %0d",
                     expected, slow_dma_data_memory_dut.counter);
        end else begin
            $display("PASS %m: counter = %0d",
                     slow_dma_data_memory_dut.counter);
        end
    end
endtask

task check_slow_dma_memory_memory;
    input [9:0] address;
    input [31:0] expected;
    reg [31:0] actual;
    begin
        actual = slow_dma_data_memory_dut.memory[address[9:2]];

        if (actual !== expected) begin
            errors = errors + 1;
            $display("FAIL %m: memory at 0x%03h expected 0x%08h, got 0x%08h",
                     address, expected, actual);
        end else begin
            $display("PASS %m: memory at 0x%03h = 0x%08h", address, actual);
        end
    end
endtask