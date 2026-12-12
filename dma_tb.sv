module dma_tb;
localparam  int ADDR_WIDTH      = 32;
localparam  int DATA_WIDTH      = 32;
localparam  int ID_WIDTH        = 3;
localparam  int MAX_OUTSTANDING_PER_LANE = 1;
localparam  int FIFO_DEPTH      = 16;
localparam  int BASE_ADDRESS    = 0;
localparam  int LAST_ADDRESS	  = 255;

localparam int MAX_SIZE = $clog2(DATA_WIDTH/8);
localparam int OUTSTANDING_WIDTH = $clog2(MAX_OUTSTANDING_PER_LANE+1);
localparam int WSTRB_WIDTH     = DATA_WIDTH / 8;
localparam int MEMORY_NOT_READY_CYCLES = 1;
localparam int  MEMORY_LATENCY_CYCLES = 1;


localparam logic FIFO_REQUEST_EXIST = MAX_OUTSTANDING_PER_LANE>1;
localparam logic [1:0] BURST_FIXED = 2'b00;
localparam logic [1:0] BURST_INCR  = 2'b01;
localparam logic [1:0] BURST_WRAP  = 2'b10;
localparam int MAX_BURST_WIDTH = $clog2(LAST_ADDRESS/4096 - BASE_ADDRESS/4096 + 2);
integer errors;


// Clock and reset
logic                  clock;
logic                  reset_n;

// CPU command
logic                  cpu_cmd_valid;
logic                  cpu_cmd_ready;
logic [ADDR_WIDTH-1:0]  cpu_cmd_src_addr;
logic [ADDR_WIDTH-1:0]  cpu_cmd_dst_addr;
logic [9:0]            cpu_cmd_byte_count;
logic                  cpu_cmd_result_valid;
logic                  cpu_cmd_result;

// AXI write address (AW)
logic                  m_axi_awvalid;
logic                  m_axi_awready;
logic [ADDR_WIDTH-1:0]  m_axi_awaddr;
logic [7:0]            m_axi_awlen;
logic [2:0]            m_axi_awsize;
logic [1:0]            m_axi_awburst;
logic [ID_WIDTH-1:0]   m_axi_awid;
logic [2:0]            m_axi_awprot;

// AXI read address (AR)
logic                  m_axi_arvalid;
logic                  m_axi_arready;
logic [ADDR_WIDTH-1:0]  m_axi_araddr;
logic [7:0]            m_axi_arlen;
logic [2:0]            m_axi_arsize;
logic [1:0]            m_axi_arburst;
logic [ID_WIDTH-1:0]   m_axi_arid;
logic [2:0]            m_axi_arprot;

// AXI write data (W)
logic                  m_axi_wvalid;
logic                  m_axi_wready;
logic [DATA_WIDTH-1:0]  m_axi_wdata;
logic [WSTRB_WIDTH-1:0] m_axi_wstrb;
logic                  m_axi_wlast;

// AXI write response (B)
logic                  m_axi_bvalid;
logic                  m_axi_bready;
logic [1:0]            m_axi_bresp;
logic [ID_WIDTH-1:0]   m_axi_bid;

// AXI read data (R)
logic                  m_axi_rvalid;
logic                  m_axi_rready;
logic [DATA_WIDTH-1:0]  m_axi_rdata;
logic [1:0]            m_axi_rresp;
logic                  m_axi_rlast;
logic [ID_WIDTH-1:0]   m_axi_rid;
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
    .cpu_cmd_byte_count   (cpu_cmd_byte_count),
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
`include "dma_tasks.svh"

typedef struct packed{
	logic [31:0] addr;
	logic [7:0] len;
	logic [ID_WIDTH-1:0] id;
}ar_request_t
ar_request_t ar_request_queue[$];
ar_request_t ar_request_pop;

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
    input  logic [9:0]             test_cpu_cmd_byte_count

);
integer i,j; 

@(negedge clock);
#1;
$display("Setting up cpu request this cycle");
cpu_cmd_valid=test_cpu_cmd_valid;
cpu_cmd_src_addr=test_cpu_cmd_src_addr;
cpu_cmd_byte_count=test_cpu_cmd_byte_count;
check_cpu_cmd_ready(1'b1);
@(posedge clock);
#1;
$display("dma assert arvalid this cycle");
cpu_cmd_valid='0;
check_m_axi_arvalid(1'b1);


for(int i = 0; i<MEMORY_NOT_READY_CYCLES; i++) begin
@(posedge clock);
#1;
check_m_axi_arvalid(1'b1);
end
$display("dma and memory handshake ar this cycle");
m_axi_arready=1'b1;
check_fifo_arrequest_empty(1'b1);

@(posedge clock);
#1;
$display("Memory enter its first cycle of processing");
m_axi_arready=1'b0;
check_num_ar_accepted({MAX_BURST_WIDTH{1'b1}});
check_m_axi_arvalid(1'b0);
check_ar_state(3'd0);

for(int i =0; i<((test_cpu_cmd_byte_count + WSTRB_WIDTH - 1)/ WSTRB_WIDTH); i++) begin

	for(j = 0; j<MEMORY_LATENCY_CYCLES;j++) begin
		@(posedge clock);
		#1;
		m_axi_rvalid       = 1'b0;
		$display("Memory processing, cycle: %0d, beat: %0d",j,i);

	end
		$display("Memory present read data, beat: %0d",i);
		m_axi_rvalid       = 1'b1;
		m_axi_rdata        = i;
		if(i==((test_cpu_cmd_byte_count + WSTRB_WIDTH - 1)/ WSTRB_WIDTH)-1) m_axi_rlast = 1'b1;
		else m_axi_rlast        = 1'b0;
		wait (m_axi_rready == 1'b1);
		$display("dma accept read data");
		//check_arrequest_current_len(0);
		//check_rdata_beat_counter(0);

end
@(posedge clock);
#1;
$display("First cycle after read processing is done");
m_axi_rvalid       = 1'b0;
m_axi_rlast        = 1'b0;
check_num_ar_accepted(0);
for(int i =0; i<((test_cpu_cmd_byte_count + WSTRB_WIDTH - 1)/ WSTRB_WIDTH); i++) begin
check_fifo_rrdata_memory(i,i);//because it is a fifo, change the index of fifo that correlates to current read position
#1;
end



endtask

always begin
if(m_axi_rvalid && m_axi_rready && m_axi_rlast) 
			
end

always_ff @(posedge clock or negedge reset_n) begin
	if(!reset_n) num_ar_accepted_memory <= 0;
	else begin
		if(m_axi_rvalid && m_axi_rready && m_axi_rlast) begin
			num_ar_accepted_memory <= num_ar_accepted_memory-1;
		
		end
	end

end

always_ff @(posedge clock or negedge reset_n) begin
	if(!reset_n) num_ar_accepted_memory <= 0;
	else begin
		case({m_axi_arvalid && m_axi_arready,m_axi_rvalid && m_axi_rready && m_axi_rlast})
	
		2'b00:
		2'b01: begin 
			num_ar_accepted_memory <= num_ar_accepted_memory-1 ;
			if(num_ar_accepted_memory>1) current_ar <= ar_request_queue.pop_front();
		end
		2'b10: begin 
			num_ar_accepted_memory <= num_ar_accepted_memory+1 ;
			if(num_ar_accepted_memory==0) current_ar <= '{addr:m_axi_araddr
			,len:m_axi_arlen,id:m_axi_arid};
			else begin ar_request_queue.push_back('{addr:m_axi_araddr
			,len:m_axi_arlen,id:m_axi_arid} );		
				current_request			
		end
		2'b11: begin
			if(num_ar_accepted_memory==1) current_ar <= '{addr:m_axi_araddr
			,len:m_axi_arlen,id:m_axi_arid};
			else begin ar_request_queue.push_back('{addr:m_axi_araddr
			,len:m_axi_arlen,id:m_axi_arid} );		
				current_request
			end
		
		end
	
		if(m_axi_arvalid && m_axi_arready) begin
			if(num_ar_accepted_memory==0) current_ar <= '{addr:m_axi_araddr
			,len:m_axi_arlen,id:m_axi_arid}; 
			else ar_request_queue.push_back('{addr:m_axi_araddr
			,len:m_axi_arlen,id:m_axi_arid} ); 
			num_ar_accepted_memory <= num_ar_accepted_memory+1;
		
		end
	end
end

initial begin
	forever begin
		wait(
	
	
	end


end

initial begin
errors = 0;
reset_n            = '0;

// CPU command
cpu_cmd_valid      = '0;
cpu_cmd_src_addr   = '0;
cpu_cmd_dst_addr   = '0;
cpu_cmd_byte_count = '0;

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

/*task request_and_check(
    input  logic                   test_cpu_cmd_valid,
    input  logic [ADDR_WIDTH-1:0]  test_cpu_cmd_src_addr,
    input  logic [9:0]             test_cpu_cmd_beat_count

);*/

request_and_check(1'b1,'0,10'd4);
request_and_check(1'b1,'0,10'd12);

	 if (errors == 0)
        $display("ALL dma_tb TESTS PASSED");
    else
        $display("%0d dma_tb TESTS FAILED", errors);

    $finish;
end


endmodule
