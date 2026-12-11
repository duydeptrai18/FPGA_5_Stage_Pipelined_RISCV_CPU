module dma_tb;

localparam int ADDR_WIDTH               = 32;
localparam int DATA_WIDTH               = 32;
localparam int ID_WIDTH                 = 1;
localparam int MAX_OUTSTANDING_PER_LANE = 3;
localparam int FIFO_DEPTH               = 16;
localparam int WSTRB_WIDTH              = DATA_WIDTH / 8;

integer errors;
// Clock and reset
logic                   clock;
logic                   reset_n;

// CPU command
logic                   cpu_cmd_valid;
logic                   cpu_cmd_ready;
logic [ADDR_WIDTH-1:0]  cpu_cmd_src_addr;
logic [ADDR_WIDTH-1:0]  cpu_cmd_dst_addr;
logic [9:0]             cpu_cmd_beat_count;
logic                   cpu_cmd_result_valid;
logic                   cpu_cmd_result;

// AXI write address (AW)
logic                   m_axi_awvalid;
logic                   m_axi_awready;
logic [ADDR_WIDTH-1:0]  m_axi_awaddr;
logic [7:0]             m_axi_awlen;
logic [2:0]             m_axi_awsize;
logic [1:0]             m_axi_awburst;
logic [ID_WIDTH-1:0]    m_axi_awid;
logic [2:0]             m_axi_awprot;

// AXI read address (AR)
logic                   m_axi_arvalid;
logic                   m_axi_arready;
logic [ADDR_WIDTH-1:0]  m_axi_araddr;
logic [7:0]             m_axi_arlen;
logic [2:0]             m_axi_arsize;
logic [1:0]             m_axi_arburst;
logic [ID_WIDTH-1:0]    m_axi_arid;
logic [2:0]             m_axi_arprot;

// AXI write data (W)
logic                   m_axi_wvalid;
logic                   m_axi_wready;
logic [DATA_WIDTH-1:0]  m_axi_wdata;
logic [WSTRB_WIDTH-1:0] m_axi_wstrb;
logic                   m_axi_wlast;

// AXI write response (B)
logic                   m_axi_bvalid;
logic                   m_axi_bready;
logic [1:0]             m_axi_bresp;
logic [ID_WIDTH-1:0]    m_axi_bid;

// AXI read data (R)
logic                   m_axi_rvalid;
logic                   m_axi_rready;
logic [DATA_WIDTH-1:0]  m_axi_rdata;
logic [1:0]             m_axi_rresp;
logic                   m_axi_rlast;
logic [ID_WIDTH-1:0]    m_axi_rid;

dma #(
    .ADDR_WIDTH               (ADDR_WIDTH),
    .DATA_WIDTH               (DATA_WIDTH),
    .ID_WIDTH                 (ID_WIDTH),
    .MAX_OUTSTANDING_PER_LANE (MAX_OUTSTANDING_PER_LANE),
    .FIFO_DEPTH               (FIFO_DEPTH)
) dma_dut (
    // Clock and reset
    .clock                (clock),
    .reset_n              (reset_n),

    // CPU command
    .cpu_cmd_valid        (cpu_cmd_valid),
    .cpu_cmd_ready        (cpu_cmd_ready),
    .cpu_cmd_src_addr     (cpu_cmd_src_addr),
    .cpu_cmd_dst_addr     (cpu_cmd_dst_addr),
    .cpu_cmd_beat_count   (cpu_cmd_beat_count),
    .cpu_cmd_result_valid (cpu_cmd_result_valid),
    .cpu_cmd_result       (cpu_cmd_result),

    // AXI write address (AW)
    .m_axi_awvalid        (m_axi_awvalid),
    .m_axi_awready        (m_axi_awready),
    .m_axi_awaddr         (m_axi_awaddr),
    .m_axi_awlen          (m_axi_awlen),
    .m_axi_awsize         (m_axi_awsize),
    .m_axi_awburst        (m_axi_awburst),
    .m_axi_awid           (m_axi_awid),
    .m_axi_awprot         (m_axi_awprot),

    // AXI read address (AR)
    .m_axi_arvalid        (m_axi_arvalid),
    .m_axi_arready        (m_axi_arready),
    .m_axi_araddr         (m_axi_araddr),
    .m_axi_arlen          (m_axi_arlen),
    .m_axi_arsize         (m_axi_arsize),
    .m_axi_arburst        (m_axi_arburst),
    .m_axi_arid           (m_axi_arid),
    .m_axi_arprot         (m_axi_arprot),

    // AXI write data (W)
    .m_axi_wvalid         (m_axi_wvalid),
    .m_axi_wready         (m_axi_wready),
    .m_axi_wdata          (m_axi_wdata),
    .m_axi_wstrb          (m_axi_wstrb),
    .m_axi_wlast          (m_axi_wlast),

    // AXI write response (B)
    .m_axi_bvalid         (m_axi_bvalid),
    .m_axi_bready         (m_axi_bready),
    .m_axi_bresp          (m_axi_bresp),
    .m_axi_bid            (m_axi_bid),

    // AXI read data (R)
    .m_axi_rvalid         (m_axi_rvalid),
    .m_axi_rready         (m_axi_rready),
    .m_axi_rdata          (m_axi_rdata),
    .m_axi_rresp          (m_axi_rresp),
    .m_axi_rlast          (m_axi_rlast),
    .m_axi_rid            (m_axi_rid)
);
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

    actual = dma_dut.gen_fifo.fifo_rrdata_unit.memory[memory_index];

    if (actual !== expected) begin
        errors++;
        $display("FAIL %m: memory[%0d] expected 0x%0h, got 0x%0h",
                 memory_index, expected, actual);
    end else begin
        $display("PASS %m: memory[%0d] = 0x%0h", memory_index, actual);
    end
endtask

initial begin
#100000;
$fatal(1,"Timed out");
end

initial begin
clock=1'b0;
forever #5 clock=~clock;
end

task request_and_check(
    input  logic                   test_cpu_cmd_valid,
    input  logic [ADDR_WIDTH-1:0]  test_cpu_cmd_src_addr,
    input  logic [9:0]             test_cpu_cmd_beat_count

);
integer i,j; 

@(negedge clock);
#1;
$display("Setting up cpu request this cycle");
cpu_cmd_valid=test_cpu_cmd_valid;
cpu_cmd_src_addr=test_cpu_cmd_src_addr;
cpu_cmd_beat_count=test_cpu_cmd_beat_count;

@(posedge clock);
#1;
$display("dma assert arvalid this cycle");
cpu_cmd_valid='0;
check_m_axi_arvalid(1'b1);

for(int i = 0; i<memory_not_ready_cycles; i++) begin
@(posedge clock);
#1;
end
$display("dma and memory handshake ar this cycle");

@(posedge clock);
#1;
$display("Memory enter its first cycle of processing");
check_num_ar_accepted(1);
check_m_axi_arvalid(1'b0);

for(int i =0; i<test_cpu_cmd_beat_count; i++) begin

	for(j = 0; j<memory_latency_cycles;j++) begin
		@(posedge clock);
		#1;
		m_axi_rvalid       = 1'b0;
		$display("Memory processing, cycle: %0d, beat: %0d",j,i);

	end
		$display("Memory present read data, beat: %0d",i);
		m_axi_rvalid       = 1'b1;
		m_axi_rdata        = i;
		if(i==test_cpu_cmd_beat_count-1) m_axi_rlast        = 1'b1;
		else m_axi_rlast        = 1'b0;
		wait (m_axi_rready == 1'b1);
		$display("dma accept read data");

end
@(posedge clock);
#1;
$display("First cycle after read processing is done");
check_num_ar_accepted(0);
for(int i =0; i<test_cpu_cmd_beat_count; i++) begin
check_fifo_rrdata_memory(i,i);
#1;
end
m_axi_rvalid       = 1'b0;
m_axi_rlast        = 1'b0;








endtask

initial begin
errors = 0;
reset_n            = '0;

// CPU command
cpu_cmd_valid      = '0;
cpu_cmd_src_addr   = '0;
cpu_cmd_dst_addr   = '0;
cpu_cmd_beat_count = '0;

// AXI write address (AW)
m_axi_awready      = '0;

// AXI read address (AR)
m_axi_arready      = '0;

// AXI write data (W)
m_axi_wready       = '0;

// AXI write response (B)
m_axi_bvalid       = '0;
m_axi_bresp        = '0;
m_axi_bid          = '0;

// AXI read data (R)
m_axi_rvalid       = '0;
m_axi_rdata        = '0;
m_axi_rresp        = '0;
m_axi_rlast        = '0;
m_axi_rid          = '0;

@(posedge clock);
#1;
reset_n            = 1'b1;
m_axi_awready      = 1'b1;
m_axi_arready      = 1'b1;

end


endmodule
