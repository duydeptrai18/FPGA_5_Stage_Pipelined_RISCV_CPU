assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && m_axi_arready)
|=>(dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)+1'b1)
)else $error("dma_dut.num_ar_accepted dont increment when memory accepts ar, Cycle:%0d,current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));

cover property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && m_axi_arready)
##1 (dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)+1)
)$display("dma_dut.num_ar_accepted increments correctly. Cycle:%0d,current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted)); 

/*cover property (@(posedge clock) disable iff (!reset_n)
    m_axi_arvalid && m_axi_arready
)
    $display("AR handshake at cycle %0d", $sampled(cycle_count));
*/

assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast)
|=>(dma_dut.num_ar_accepted == $past(dma_dut.num_ar_accepted)-1'b1)
)else $error("cycle: %0d, num_ar_accepted dont deincrement when memory finishes ar, current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.num_ar_accepted), $past(dma_dut.num_ar_accepted));

assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_rvalid && m_axi_rready && m_axi_rlast)
|=>(dma_dut.read_outs_counter == $past(dma_dut.read_outs_counter)-1'b1)
)else $error("cycle: %0d, read_outs_counter dont deincrement when memory finishes ar, current:%0d, past:%0d",
$sampled(cycle_count), $sampled(dma_dut.read_outs_counter), $past(dma_dut.read_outs_counter));

assert property (@(posedge clock) disable iff(!reset_n)
(m_axi_arvalid && !m_axi_arready)
|=>(m_axi_arvalid && $stable(m_axi_araddr) && $stable(m_axi_arlen) && $stable(m_axi_arsize) 
&& $stable(m_axi_arburst) && $stable(m_axi_arid) && $stable(m_axi_arprot))
)else $error("dma doesn't hold ar when memory is not ready");