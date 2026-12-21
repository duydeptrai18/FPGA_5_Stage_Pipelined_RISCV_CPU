//1. When memory accepted dma request but dma didn't accept memory last request's reponse, dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)+1
assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && m_axi_arready && !(m_axi_rvalid && m_axi_rready && m_axi_rlast))
|=>(dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)+1)
)else begin
    errors++;
    $error("dma_dut.num_ar_accepted dont increment when memory accepts ar, Cycle:%0d,current:%0d, past:%0d",
    $sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));
end

cover property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && m_axi_arready && !(m_axi_rvalid && m_axi_rready && m_axi_rlast))
##1 (dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)+1)
)$display("Assertion passed: dma_dut.num_ar_accepted increments correctly when memory accepts ar. Cycle:%0d,current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted)); 


//2. When dma accepted memory last request's reponse but memory didn't accept dma request, dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)-1
assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast && !(m_axi_arvalid && m_axi_arready))
|=>(dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)-1)
)else begin
    errors++;
    $error("num_ar_accepted dont deincrement when memory finishes ar, Cycle: %0d, current:%0d, past:%0d",
    $sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));
end

cover property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast && !(m_axi_arvalid && m_axi_arready))
##1 (dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)-1)
)$display("Assertion passed: num_ar_accepted deincrement when memory finishes ar, Cycle: %0d, current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));


//3. When memory accepted dma request and dma accepted memory last request's reponse, dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)
assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast && m_axi_arvalid && m_axi_arready)
|=>(dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted))
)else begin
    errors++;
    $error("num_ar_accepted dont stay constant when memory accepts dma's request and when dma accepts the finished ar, Cycle: %0d, current:%0d, past:%0d",
    $sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));
end

cover property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast && m_axi_arvalid && m_axi_arready)
##1 (dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted))
)$display("Assertion passed: num_ar_accepted stays constant when memory accepts dma's request and when dma accepts the finished ar, Cycle: %0d, current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));


//4. When the DMA accepts a CPU request but does not accept the final memory response,
//   read_outs_counter == $past(read_outs_counter) + $past(num_ar_burst).
assert property (@(posedge clock) disable iff(!reset_n)
(cpu_cmd_valid && cpu_cmd_ready && !(m_axi_rvalid && m_axi_rready && m_axi_rlast))
|=>(dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter) + $past(dma_dut.num_ar_burst))
)else begin
    errors++;
    $error("read_outs_counter did not increment correctly when the DMA accepted a CPU request. Cycle: %0d, current: %0d, past: %0d",
    $sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));
end

cover property (@(posedge clock) disable iff(!reset_n)
(cpu_cmd_valid && cpu_cmd_ready && !(m_axi_rvalid && m_axi_rready && m_axi_rlast))
##1 (dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter) + $past(dma_dut.num_ar_burst))
)$display("Assertion passed: read_outs_counter incremented correctly when the DMA accepted a CPU request. Cycle: %0d, current: %0d, past: %0d",
$sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));


//5. When the DMA accepts the final memory response but does not accept a CPU request,
//   read_outs_counter == $past(read_outs_counter) - 1.
assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast && !(cpu_cmd_valid && cpu_cmd_ready))
|=>(dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter) - 1)
)else begin
    errors++;
    $error("read_outs_counter did not decrement correctly when the DMA accepted the final memory response. Cycle: %0d, current: %0d, past: %0d",
    $sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));
end

cover property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast && !(cpu_cmd_valid && cpu_cmd_ready))
##1 (dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter) - 1)
)$display("Assertion passed: read_outs_counter decremented correctly when the DMA accepted the final memory response. Cycle: %0d, current: %0d, past: %0d",
$sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));


//6. When the DMA accepts both a CPU request and the final memory response,
//   read_outs_counter == $past(read_outs_counter) + $past(num_ar_burst) - 1.
assert property (@(posedge clock) disable iff(!reset_n)
(cpu_cmd_valid && cpu_cmd_ready && m_axi_rlast && m_axi_rvalid && m_axi_rready)
|=>(dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter) + $past(dma_dut.num_ar_burst) - 1)
)else begin
    errors++;
    $error("read_outs_counter did not update correctly when the DMA accepted both a CPU request and the final memory response. Cycle: %0d, current: %0d, past: %0d",
    $sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));
end

cover property (@(posedge clock) disable iff(!reset_n)
(cpu_cmd_valid && cpu_cmd_ready && m_axi_rlast && m_axi_rvalid && m_axi_rready)
##1 (dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter) + $past(dma_dut.num_ar_burst) - 1)
)$display("Assertion passed: read_outs_counter updated correctly when the DMA accepted both a CPU request and the final memory response. Cycle: %0d, current: %0d, past: %0d",
$sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));


//7. When memory is not ready to accept dma request, dma must hold its ar request
assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && !m_axi_arready)
|=>(m_axi_arvalid && $stable(m_axi_araddr) && $stable(m_axi_arlen) && $stable(m_axi_arsize) 
&& $stable(m_axi_arburst) && $stable(m_axi_arid) && $stable(m_axi_arprot))
)else begin
    errors++;
    $error("DMA didn't hold ARVALID and all AR signals stable when memory was not ready");
end

cover property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && !m_axi_arready)
##1 (m_axi_arvalid && $stable(m_axi_araddr) && $stable(m_axi_arlen) && $stable(m_axi_arsize)
&& $stable(m_axi_arburst) && $stable(m_axi_arid) && $stable(m_axi_arprot))
)$display("Assertion passed: DMA held ARVALID and all AR signals stable when memory was not ready. Cycle: %0d",
$sampled(cycle_count));

//8. read_len_not_match can never be 1
assert property (@(posedge clock) disable iff(!reset_n)
    dma_dut.read_len_not_match == 1'b0
) else begin
    errors++;
    $error("read_len_not_match must never be 1. Cycle: %0d", $sampled(cycle_count));
end