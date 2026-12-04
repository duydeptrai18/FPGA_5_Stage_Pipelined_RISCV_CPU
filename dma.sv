module dma #(
    parameter  int ADDR_WIDTH      = 32,
    parameter  int DATA_WIDTH      = 32,
    parameter  int ID_WIDTH        = 3,
    parameter  int MAX_OUTSTANDING_PER_LANE = 1,
    parameter  int FIFO_DEPTH      = 16,
	
	 localparam int MAX_SIZE = $log2(DATA_WIDTH/8),
    localparam int OUTSTANDING_WIDTH = $clog2(MAX_OUTSTANDING_PER_LANE+1),
    localparam int WSTRB_WIDTH     = DATA_WIDTH / 8,
    localparam int REQUEST_FIFO_WIDTH   = $bits(request_t),
	 
	 localparam logic FIFO_REQUEST_EXIST = MAX_OUTSTANDING_PER_LANE>1,
	 localparam logic [1:0] BURST_FIXED = 2'b00,
	 localparam logic [1:0] BURST_INCR  = 2'b01,
	 localparam logic [1:0] BURST_WRAP  = 2'b10
     localparam int MAX_BURST_WIDTH = $clog2($floor(LAST_ADDRESS/4096) - $floor(BASE_ADDRESS/4096) + 1)

)(
    // Clock and reset
    input  logic                   clock,
    input  logic                   reset_n,

    // CPU command
    input  logic                   cpu_cmd_valid,
    output logic                   cpu_cmd_ready,
    input  logic [ADDR_WIDTH-1:0]  cpu_cmd_src_addr,
    input  logic [ADDR_WIDTH-1:0]  cpu_cmd_dst_addr,
    input  logic [9:0]             cpu_cmd_beat_count, // Up to 1023 beats per command
	 output logic 						  cpu_cmd_result_valid,
	 output logic 						  cpu_cmd_result,

    // AXI write address (AW)
    output logic                   m_axi_awvalid,
    input  logic                   m_axi_awready,
    output logic [ADDR_WIDTH-1:0]  m_axi_awaddr,
    output logic [7:0]             m_axi_awlen,        // Beats in this burst minus 1
    output logic [2:0]             m_axi_awsize,       // log2(bytes per beat)
    output logic [1:0]             m_axi_awburst,      // FIXED, INCR, or WRAP
    output logic [ID_WIDTH-1:0]    m_axi_awid,
    output logic [2:0]             m_axi_awprot,

    // AXI read address (AR)
    output logic                   m_axi_arvalid,
    input  logic                   m_axi_arready,
    output logic [ADDR_WIDTH-1:0]  m_axi_araddr,
    output logic [7:0]             m_axi_arlen,        // Beats in this burst minus 1
    output logic [2:0]             m_axi_arsize,       // log2(bytes per beat)
    output logic [1:0]             m_axi_arburst,      // FIXED, INCR, or WRAP
    output logic [ID_WIDTH-1:0]    m_axi_arid,
    output logic [2:0]             m_axi_arprot,

    // AXI write data (W)
    output logic                   m_axi_wvalid,
    input  logic                   m_axi_wready,
    output logic [DATA_WIDTH-1:0]  m_axi_wdata,
    output logic [WSTRB_WIDTH-1:0] m_axi_wstrb,        // One enable bit per byte lane
    output logic                   m_axi_wlast,

    // AXI write response (B)
    input  logic                   m_axi_bvalid,
    output logic                   m_axi_bready,
    input  logic [1:0]             m_axi_bresp,
    input  logic [ID_WIDTH-1:0]    m_axi_bid,

    // AXI read data (R)
    input  logic                   m_axi_rvalid,
    output logic                   m_axi_rready,
    input  logic [DATA_WIDTH-1:0]  m_axi_rdata,
    input  logic [1:0]             m_axi_rresp,
    input  logic                   m_axi_rlast,
    input  logic [ID_WIDTH-1:0]    m_axi_rid
);

initial begin : check_parameters
        bit invalid_param;
        invalid_param = 1'b0;

        if (!(DATA_WIDTH inside {8, 16, 32, 64, 128, 256, 512, 1024})) begin
            $error("Invalid DATA_WIDTH: %0d", DATA_WIDTH);
            invalid_param = 1'b1;
        end

        if (ADDR_WIDTH <= 0 || ADDR_WIDTH > 64) begin
            $error("Invalid ADDR_WIDTH: %0d", ADDR_WIDTH);
            invalid_param = 1'b1;
        end

        if (ADDR_WIDTH < $clog2(DATA_WIDTH / 8)) begin
            $error("ADDR_WIDTH (%0d) too small for DATA_WIDTH (%0d)",
                   ADDR_WIDTH, DATA_WIDTH);
            invalid_param = 1'b1;
        end

        if (ID_WIDTH <= 0) begin
            $error("Invalid ID_WIDTH: %0d", ID_WIDTH);
            invalid_param = 1'b1;
        end

        if (MAX_OUTSTANDING_PER_LANE <= 0) begin
            $error("Invalid MAX_OUTSTANDING: %0d", MAX_OUTSTANDING_PER_LANE);
            invalid_param = 1'b1;
        end

        if (FIFO_DEPTH < 1) begin
            $error("Invalid FIFO_DEPTH: %0d", FIFO_DEPTH);
            invalid_param = 1'b1;
        end

        if (invalid_param)
            $fatal(1, "Invalid DMA parameters");
end
//IDLE: state where read or write lane doesn't have any pending requests.
typedef enum logic [2:0]{
	IDLE,
    PUSH_RESERVED_REQUEST,
} ar_state_t
ar_state_t ar_state;

typedef enum logic [1:0]{
	IDLE,
   HOLD_W_DATA,
} w_state_t
w_state_t w_state;

dma_state_t dma_read_state, dma_write_state; 
logic [(OUTSTANDING_WIDTH-1):0] write_outs_counter, read_outs_counter;
wire write_lane_full = (write_outs_counter == MAX_OUTSTANDING_PER_LANE);
wire read_lane_full  = (read_outs_counter == MAX_OUTSTANDING_PER_LANE);

assign cpu_cmd_ready = (read_outs_counter+num_read_request) < MAX_OUTSTANDING_PER_LANE || (write_outs_counter+num_write_request) < MAX_OUTSTANDING_PER_LANE ;

logic fifo_write_rrdata_enable, fifo_read_rrdata_enable;
logic [DATA_WIDTH-1:0] fifo_rrdata_in, fifo_rrdata_out;
logic fifo_rrdata_full,fifo_rrdata_empty;

fifo #(
		.FIFO_DEPTH(FIFO_DEPTH),
		.FIFO_DATA_SIZE(DATA_WIDTH)
) fifo_rrdata_unit(
            	.clock(clock),
            	.reset_n(reset_n),
            	.write_enable(fifo_write_rrdata_enable),
            	.read_enable(fifo_read_rrdata_enable),
            	.write_data(fifo_rrdata_in),
            	.read_data(fifo_rrdata_out),
            	.fifo_full(fifo_rrdata_full),
            	.fifo_empty(fifo_rrdata_empty)
);
always_comb begin
fifo_read_rrdata_enable = 1'b0;

if(m_axi_wvalid && m_axi_wready && !fifo_rrdata_empty) fifo_read_rrdata_enable = 1'b1;

end


always_comb begin
fifo_write_rrdata_enable = 1'b0;

if(m_axi_wvalid && !m_axi_wready && !fifo_rrdata_full) fifo_write_rrdata_enable = 1'b1;

end


typedef struct packed {
     logic [ADDR_WIDTH-1:0]  addr,
     logic [7:0]             len,        
     logic [2:0]             size,       
     logic [1:0]             burst,     
     logic [ID_WIDTH-1:0]    id,
     logic [2:0]             prot,
} request_t

wire fifo_write_arrequest_enable = cpu_cmd_valid && cpu_cmd_ready;
wire fifo_read_arrequest_enable;
logic fifo_arrequest_full, fifo_arrequest_empty;
request_t fifo_arrequest_out;
wire request_t fifo_arrequest_in;
always_comb begin
if(num_ar_counter == num_ar_counter_temp - 1'b1)
	fifo_arrequest_in = '{ 
	addr:4096 * (src_addr_block_position_temp + num_ar_counter),
	len: $ceil((end_addr_temp-(4096 * (src_addr_block_position_temp+num_ar_counter)))/WSTRB_WIDTH) -1'd1,
	size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
	};

else if(num_ar_counter < num_ar_counter_temp - 1'b1) 
	fifo_arrequest_in = '{ 
	addr:4096 * (src_addr_block_position_temp + num_ar_counter),
	len: m_axi_arlen<= 4096/WSTRB_WIDTH -1'd1,
	size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
	};

end


logic fifo_write_awrequest_enable,fifo_read_awrequest_enable;
logic fifo_awrequest_full, fifo_awrequest_empty;	
wire request_t fifo_awrequest_in= '{ 
	addr: , len: , size: , burst: , id: , prot: 
}; 
request_t fifo_awrequest_out;

generate
if(FIFO_REQUEST_EXIST)begin: gen_request_fifo
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
	)fifo_arrequest_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_arrequest_enable),
					.read_enable(fifo_read_arrequest_enable),
					.write_data(fifo_arrequest_in),
					.read_data(fifo_arrequest_out),
					.fifo_full(fifo_arrequest_full),
					.fifo_empty(fifo_arrequest_empty)
	);
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
	)fifo_awrequest_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_awrequest_enable),
					.read_enable(fifo_read_awrequest_enable),
					.write_data(fifo_awrequest_in),
					.read_data(fifo_awrequest_out),
					.fifo_full(fifo_awrequest_full),
					.fifo_empty(fifo_awrequest_empty)
	);
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(2)
	)fifo_error_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_error_enable),
					.read_enable(fifo_read_error_enable),
					.write_data(fifo_error_in),
					.read_data(fifo_error_out),
					.fifo_full(fifo_error_full),
					.fifo_empty(fifo_error_empty)
	);	
end
endgenerate
 
logic [(MAX_BURST_WIDTH-1):0] num_read_burst;
logic [(MAX_BURST_WIDTH-1):0] num_write_burst;
logic [ADDR_WIDTH:0] end_read_addr;
logic [ADDR_WIDTH:0] end_write_addr;
logic request_out_of_range;
logic exceed_max_burst;
logic [3:0] src_addr_block_position;
logic [3:0] dst_addr_block_position;
always_comb begin
	end_read_addr = {1'b0,cpu_cmd_src_addr}+{1'b0,cpu_cmd_byte_count};
	end_write_addr = {1'b0,cpu_cmd_dst_addr}+{1'b0,cpu_cmd_byte_count};
	src_addr_block_position= $floor(cpu_cmd_src_addr/4096); //block 0 means from byte 0 to byte 4095.
	num_read_burst=$floor((cpu_cmd_src_addr+cpu_cmd_byte_count)/4096) - $floor(cpu_cmd_src_addr/4096) + 1;
	dst_addr_block_position= $floor(cpu_cmd_dst_addr/4096); //block 0 means from byte 0 to byte 4095.
	num_write_burst=$floor((cpu_cmd_dst_addr+cpu_cmd_byte_count)/4096) - $floor(cpu_cmd_dst_addr/4096) + 1;
	
	request_out_of_range = cpu_cmd_src_addr<BASE_ADDRESS || cpu_cmd_src_addr>LAST_ADDRESS || cpu_cmd_dst_addr<BASE_ADDRESS || cpu_cmd_dst_addr>LAST_ADDRESS || end_read_addr>LAST_ADDRESS || end_write_addr>LAST_ADDRESS;
	//exceed_max_burst = num_read_burst>MAX_OUTSTANDING_PER_LANE || num_write_burst>MAX_OUTSTANDING_PER_LANE;
	
end

typedef enum logic [1:0]{
	OK,
   ERROR,
} fifo_error_t
fifo_error_t fifo_error_in;
always_comb begin
	fifo_write_error_enable = 1'b0;
	fifo_error_in = OK;
	if(cpu_cmd_valid && cpu_cmd_ready) begin
		if(request_out_of_range) begin
			if(FIFO_REQUEST_EXIST && !fifo_error_empty) begin
				fifo_write_error_enable = 1'b1;
				fifo_error_in = ERROR;
			end
		end
	
	end
end

always_comb begin
	fifo_read_error_enable = 1'b0;


end

always_ff @(posedge clock or negedge reset_n) begin
    if (!reset_n) begin

		// CPU command
		cpu_cmd_ready <= 1'b1;

		// AXI write address (AW)
		m_axi_awvalid <= '0;
		m_axi_awaddr  <= '0;
		m_axi_awlen   <= '0;
		m_axi_awsize  <= '0;
		m_axi_awburst <= '0;
		m_axi_awid    <= '0;
		m_axi_awprot  <= 3'b010;

		// AXI read address (AR)
		m_axi_arvalid <= '0;
		m_axi_araddr  <= '0;
		m_axi_arlen   <= '0;
		m_axi_arsize  <= '0;
		m_axi_arburst <= '0;
		m_axi_arid    <= '0;
		m_axi_arprot  <= 3'b010;

		// AXI write data (W)
		m_axi_wvalid  <= '0;
		m_axi_wdata   <= '0;
		m_axi_wstrb   <= '0;
		m_axi_wlast   <= '0;

		// AXI write response (B) and read data (R)
		m_axi_bready  <= 1'b1;
		m_axi_rready  <= 1'b1;

		dma_state<=IDLE;

    end

//only turn off cpu read when read lane is full
//when fifo data is full, 
	 else begin
		
		case(ar_state):

		IDLE: begin
			if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin //when cpu request comes, request read and write at the same time, if it goes in this block it means read lane is still available
					if(m_axi_arvalid && m_axi_arready) begin
						if(fifo_arrequest_empty) begin
							read_outs_counter <= read_outs_counter + num_burst_request;
							m_axi_arvalid<=1'b1;
							m_axi_araddr <= cpu_cmd_src_addr;
							m_axi_arsize<=MAX_SIZE;
							if(num_burst_request==1) m_axi_arlen<= (cpu_cmd_byte_count/WSTRB_WIDTH)-1; 

							else if(num_burst_request>1) begin
								m_axi_arlen<= ((($floor(cpu_cmd_src_addr/4096)+1)*4096 - cpu_cmd_src_addr) /WSTRB_WIDTH) -1; 
								src_addr_block_position_temp <= src_addr_block_position;
								end_addr_temp <= end_addr;
								num_read_burst_temp<=num_read_burst;
								num_ar_counter <=1;
								ar_state<=RESERVE_REQUEST;
							end
						end
						else if(!fifo_arrequest_empty) begin
							m_axi_arvalid<=1'b0;
							ar_state<=WAIT_FIFO_POP;
						end
						
					end
					
					else if(m_axi_arvalid && !m_axi_arready) begin
						m_axi_arvalid<=1'b0;
						ar_state<=RESERVE_REQUEST;
					end
				
			 end
		end
		//tomorrow, fix the case when fifo is not empty and new cpu request comes, then cant just put counter = 1, have to start from 0, push the first request instead of putting it in the main line. 
		RESERVE_REQUEST: begin

			num_ar_counter<=num_ar_counter+1;
			if(m_axi_arvalid && m_axi_arready) begin//if memory wants to accept the request this cycle, dont need to write next request in reserved fifo
				if(fifo_arrequest_empty) begin
					m_axi_arvalid<=1'b1;
					m_axi_arsize<=MAX_SIZE;
					m_axi_araddr <= 4096 * (src_addr_block_position_temp+num_ar_counter);
					if(num_ar_counter == num_burst_request_temp - 1'b1) begin
						ar_state <= HOLD_REQUEST;
						m_axi_arlen<= $ceil((end_addr_temp-(4096 * (src_addr_block_position_temp+num_ar_counter)))/WSTRB_WIDTH) -1'd1;
					end
					else if(num_ar_counter<num_burst_request_temp - 1'b1) begin
						m_axi_arlen<= 4096/WSTRB_WIDTH -1'd1;//send whole block
					end
				end
				
				else begin
				
					if(num_ar_counter < num_burst_request_temp - 1'b1) begin
						m_axi_arvalid<=1'b0;
						ar_state <= WAIT_FIFO_POP;

					end

					else if(num_ar_counter == num_burst_request_temp - 1'b1) begin
						ar_state <= HOLD_REQUEST;
						m_axi_arlen<= $ceil((end_addr_temp-(4096*(src_addr_block_position_temp+num_ar_counter)))/WSTRB_WIDTH) -1'd1;
					end
				end
			end

			else if(num_ar_counter == num_burst_request_temp - 1'b1) begin
				ar_state<=HOLD_REQUEST;
			end
		end
		
		WAIT_FIFO_POP: begin //if fifo takes more cycles to return back data, just add counter to count cycles
			num_ar_counter<=num_ar_counter+1;
			ar_state<=IDLE;
			num_ar_counter<=num_ar_counter+1;			
			m_axi_arvalid<=1'b1;
			m_axi_araddr<=fifo_arrequest_out.addr;
			m_axi_arlen<=fifo_arrequest_out.len;
			m_axi_arsize<=fifo_arrequest_out.size;
			m_axi_arburst<=fifo_arrequest_out.burst;
			m_axi_arid<=fifo_arrequest_out.id;
			m_axi_arprot<=fifo_arrequest_out.prot;	
			 

		end

		


always_comb begin
fifo_read_arrequest_enable=1'b0;

if(ar_state == RESERVE_REQUEST && m_axi_arvalid && m_axi_arready && !fifo_arrequest_empty) fifo_read_arrequest_enable=1'b1;

end
		
always_comb begin
fifo_write_arrequest_enable=1'b0;

if(ar_state == RESERVE_REQUEST && m_axi_arvalid && !m_axi_arready && !fifo_arrequest_full) fifo_write_arrequest_enable=1'b1;

end
		
		case(aw_state):

		IDLE: begin
			if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin //when cpu request comes, request read and write at the same time, if it goes in this block it means read lane is still available
				/*cpu_cmd_valid<=1'b0;
				cpu_cmd_resp <= OK;	
				if(request_out_of_range || exceed_max_burst) begin
					cpu_cmd_result_valid<=1'b1;
					cpu_cmd_result <= ERROR;	
				end*/ 

					read_outs_counter = read_outs_counter + num_burst_request;
					m_axi_arvalid<=1'b1;
					m_axi_araddr <= cpu_cmd_src_addr;
					m_axi_arsize<=MAX_SIZE;
					if(num_burst_request==1) m_axi_arlen<= (cpu_cmd_byte_count/WSTRB_WIDTH)-1; 

					else if(num_burst_request>1) begin
						m_axi_arlen<= ((($floor(cpu_cmd_src_addr/4096)+1)*4096 - cpu_cmd_src_addr) /WSTRB_WIDTH) -1; 
						src_addr_block_position_temp <= src_addr_block_position;
						end_addr_temp <= end_addr;
						num_read_burst_temp<=num_read_burst;
						num_read_counter <=3'd1;
						ar_state<=RESERVE_REQUEST;
					end
	
		end
		
		RESERVE_REQUEST: begin

			num_read_counter<=num_read_counter+1'd1;
			if(m_axi_arvalid && m_axi_arready) begin//if memory wants to accept the request this cycle, dont need to write next request in reserved fifo
				m_axi_arvalid<=1'b1;
				m_axi_arsize<=MAX_SIZE;
				m_axi_araddr <= 4096 * (src_addr_block_position_temp+num_read_counter);
				if(num_read_counter == num_burst_request_temp - 1'b1) begin
					m_axi_arlen<= $ceil((end_addr_temp-(4096 * (src_addr_block_position_temp+num_read_counter)))/WSTRB_WIDTH) -1'd1;
				end
				else if(num_read_counter<num_burst_request_temp - 1'b1) begin
					m_axi_arlen<= 4096/WSTRB_WIDTH -1'd1;//send whole block
				end
			end
		
		end		
	
		case(w_state): 

		IDLE: begin
			if(rrdata_valid) begin
				rrdata_valid <= 1'b0;
				m_axi_wvalid <=1'b1;
				m_axi_wdata<= fifo_rrdata_out;
				w_state<=HOLD_W_DATA;	
			end
			else if(m_axi_rvalid && m_axi_rready) begin
				rrdata_valid <= 1'b0;
				m_axi_wvalid <=1'b1;
				m_axi_wdata<= m_axi_rdata;
				w_state<=HOLD_W_DATA;
			end
		end

		HOLD_W_DATA: begin
			if(m_axi_wvalid && m_axi_wready) begin
				m_axi_wvalid <=1'b0;
				w_state<=IDLE;
				if(!fifo_rrdata_empty) rrdata_valid <= 1'b1;
				else if(fifo_rrdata_empty) begin
					rrdata_valid <= 1'b0;
					if(m_axi_rvalid && m_axi_rready) begin
						m_axi_wvalid <=1'b1;
						m_axi_wdata<= m_axi_rdata;
						w_state<=HOLD_W_DATA;
					end
				end
			end

		end
	
	


	end




end	 


	 
	 
endmodule