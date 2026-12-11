module dma #(
    parameter  int ADDR_WIDTH      = 32,
    parameter  int DATA_WIDTH      = 32,
    parameter  int ID_WIDTH        = 3,
    parameter  int MAX_OUTSTANDING_PER_LANE = 1,
    parameter  int FIFO_DEPTH      = 16,
	 parameter  int BASE_ADDRESS    = 0,
	 parameter  int LAST_ADDRESS	  = 255,
	
	 localparam int MAX_SIZE = $clog2(DATA_WIDTH/8),
    localparam int OUTSTANDING_WIDTH = $clog2(MAX_OUTSTANDING_PER_LANE+1),
    localparam int WSTRB_WIDTH     = DATA_WIDTH / 8,

	 
 	 localparam logic FIFO_DATA_EXIST = FIFO_DEPTH>0,
	 localparam logic FIFO_REQUEST_EXIST = MAX_OUTSTANDING_PER_LANE>1,
	 localparam logic [1:0] BURST_FIXED = 2'b00,
	 localparam logic [1:0] BURST_INCR  = 2'b01,
	 localparam logic [1:0] BURST_WRAP  = 2'b10,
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
    input  logic [9:0]             cpu_cmd_byte_count, // Up to 1023 beats per command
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
//Check user parameter--------------------------------------------------------------------------------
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

//Define enum and packed varaiable----------------------------------------
typedef enum logic [2:0] {
    AR_IDLE,
    AR_RESERVE_REQUEST,
    AR_WAIT_FIFO_POP
} ar_state_t;
ar_state_t ar_state, ar_next_state;

typedef enum logic [1:0] {
    R_IDLE,
    R_WAIT_FIFO_POP
} r_state_t;
r_state_t r_state;

typedef enum logic [1:0] {
    W_IDLE,
    W_HOLD_W_DATA,
    W_WAIT_FIFO_POP
} w_state_t;
w_state_t w_state;

typedef struct packed {
     logic [ADDR_WIDTH-1:0]  addr;
     logic [7:0]             len;        
     logic [2:0]             size;       
     logic [1:0]             burst;     
     logic [ID_WIDTH-1:0]    id;
     logic [2:0]             prot;
} request_t;
localparam int REQUEST_FIFO_WIDTH   = $bits(request_t);

//calculate number of bursts in read and write lanes for each cpu request---------------------------
logic [(MAX_BURST_WIDTH-1):0] num_ar_burst;
logic [(MAX_BURST_WIDTH-1):0] num_aw_burst;
logic [ADDR_WIDTH:0] end_araddr;
logic [ADDR_WIDTH:0] end_araddr_temp;
logic [ADDR_WIDTH:0] end_awaddr;
logic request_out_of_range;
logic exceed_max_burst;
logic [3:0] src_addr_block_position;
logic [3:0] dst_addr_block_position;

logic [(ADDR_WIDTH-1):0] cpu_cmd_src_addr_temp;
logic [3:0] src_addr_block_position_temp;
logic [(MAX_BURST_WIDTH-1):0] num_ar_burst_temp;


always_comb begin
	end_araddr = {1'b0,cpu_cmd_src_addr}+{1'b0,cpu_cmd_byte_count};
	end_awaddr = {1'b0,cpu_cmd_dst_addr}+{1'b0,cpu_cmd_byte_count};
	src_addr_block_position= $floor(cpu_cmd_src_addr/4096); //block 0 means from byte 0 to byte 4095.
	num_ar_burst=$floor((cpu_cmd_src_addr+cpu_cmd_byte_count)/4096) - $floor(cpu_cmd_src_addr/4096) + 1;
	dst_addr_block_position= $floor(cpu_cmd_dst_addr/4096); //block 0 means from byte 0 to byte 4095.
	num_aw_burst=$floor((cpu_cmd_dst_addr+cpu_cmd_byte_count)/4096) - $floor(cpu_cmd_dst_addr/4096) + 1;
	
	request_out_of_range = cpu_cmd_src_addr<BASE_ADDRESS || cpu_cmd_src_addr>LAST_ADDRESS || cpu_cmd_dst_addr<BASE_ADDRESS || cpu_cmd_dst_addr>LAST_ADDRESS || end_araddr>LAST_ADDRESS || end_awaddr>LAST_ADDRESS;
	//exceed_max_burst = num_ar_burst>MAX_OUTSTANDING_PER_LANE || num_aw_burst>MAX_OUTSTANDING_PER_LANE;
	
end

//Read and write lane management--------------------------------------
logic [(OUTSTANDING_WIDTH-1):0] write_outs_counter, read_outs_counter; //indicate the current number of outstanding request in each lane	
wire write_lane_full = (write_outs_counter == MAX_OUTSTANDING_PER_LANE);
wire read_lane_full  = (read_outs_counter == MAX_OUTSTANDING_PER_LANE);
assign cpu_cmd_ready = (read_outs_counter+num_ar_burst) < MAX_OUTSTANDING_PER_LANE || (write_outs_counter+num_aw_burst) < MAX_OUTSTANDING_PER_LANE ;




//FIFO: rrdata, arrequest, arrequest_reserved, awrequest, awrequest_reserved


//arrequest FIFO:------------------------------------------------------------
logic [(MAX_BURST_WIDTH-1):0] num_ar_accepted;
logic [(MAX_BURST_WIDTH-1):0] num_ar_counter; //index of writing the read requests into fifo
request_t arrequest_current;
logic fifo_read_arrequest_enable, fifo_write_arrequest_enable;
logic fifo_arrequest_full, fifo_arrequest_empty;
request_t fifo_arrequest_in, fifo_arrequest_out;

always_comb begin
fifo_read_arrequest_enable=1'b0;
if(m_axi_arvalid && m_axi_arready && !fifo_arrequest_empty && FIFO_REQUEST_EXIST) fifo_read_arrequest_enable=1'b1;
end

always_comb begin
fifo_write_arrequest_enable=1'b0;
if((ar_state == AR_RESERVE_REQUEST || ar_state == AR_WAIT_FIFO_POP) && m_axi_arvalid && !m_axi_arready && !fifo_arrequest_full && FIFO_REQUEST_EXIST) fifo_write_arrequest_enable=1'b1;
end

always_comb begin
fifo_arrequest_in = '{ 
	addr:'0,
	len: '0,
	size:'0 , burst:'0 , id:'0 , prot:'0
};
if(FIFO_REQUEST_EXIST) begin
if(num_ar_counter == 0) begin
	if(num_ar_burst_temp == 1) 	fifo_arrequest_in = '{ 
	addr:cpu_cmd_src_addr_temp,
	len: (cpu_cmd_byte_count/WSTRB_WIDTH)-1,
	size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
	};
	else if(num_ar_burst_temp > 1)	fifo_arrequest_in = '{ 
	addr:cpu_cmd_src_addr_temp,
	len: ((($floor(cpu_cmd_src_addr/4096)+1)*4096 - cpu_cmd_src_addr) /WSTRB_WIDTH) -1,
	size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
	};
end
else if(num_ar_counter == num_ar_burst_temp - 1'b1)
	fifo_arrequest_in = '{ 
	addr:4096 * (src_addr_block_position_temp + num_ar_counter),
	len: $ceil((end_addr_temp-(4096 * (src_addr_block_position_temp+num_ar_counter)))/WSTRB_WIDTH) -1'd1,
	size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
	};
else if(num_ar_counter < num_ar_burst_temp - 1'b1) 
	fifo_arrequest_in = '{ 
	addr:4096 * (src_addr_block_position_temp + num_ar_counter),
	len: 4096/WSTRB_WIDTH -1'd1,
	size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
	};
end
end

//awrequest FIFO:------------------------------------------------------------
logic [(MAX_BURST_WIDTH-1):0] num_aw_accepted;
logic fifo_write_awrequest_enable,fifo_read_awrequest_enable;
logic fifo_awrequest_full, fifo_awrequest_empty;	
request_t fifo_awrequest_in= '{ 
	addr:'0 , len:'0  , size:'0  , burst:'0  , id:'0  , prot:'0  }; 
request_t fifo_awrequest_out;



//arrequest_reserved FIFO:------------------------------------------------------------
logic fifo_write_arrequest_reserved_enable, fifo_read_arrequest_reserved_enable;
logic fifo_arrequest_reserved_full, fifo_arrequest_reserved_empty;
request_t fifo_arrequest_reserved_in= '{ 
	addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
	burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
}; 
request_t fifo_arrequest_reserved_out;

always_comb begin
fifo_write_arrequest_reserved_enable=1'b0;
if(FIFO_REQUEST_EXIST && m_axi_arvalid && m_axi_arready && !fifo_arrequest_reserved_full && (num_ar_accepted>0)) fifo_write_arrequest_reserved_enable=1'b1;
end

always_comb begin
fifo_read_arrequest_reserved_enable=1'b0;
if(FIFO_REQUEST_EXIST && m_axi_rvalid && m_axi_rready && !fifo_arrequest_reserved_empty) fifo_read_arrequest_reserved_enable=1'b1;
end

//rrdata FIFO:-------------------------------------------------
logic [7:0] rdata_beat_counter;
logic fifo_write_rrdata_enable, fifo_read_rrdata_enable;
wire [DATA_WIDTH-1:0] fifo_rrdata_in = m_axi_rdata; 
logic [DATA_WIDTH-1:0] fifo_rrdata_out;
logic fifo_rrdata_full,fifo_rrdata_empty;
generate
if(FIFO_DEPTH>0) begin: gen_rrdata_fifo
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
end
else begin: gen_no_rrdata_fifo
assign  fifo_rrdata_out='0;
assign  fifo_rrdata_full=1'b1;
assign  fifo_rrdata_empty=1'b1;
end
endgenerate

always_comb begin
fifo_read_rrdata_enable = 1'b0;
if(num_aw_accepted>0 && FIFO_DATA_EXIST) begin
	if(!fifo_rrdata_empty) begin
		if(w_state == W_IDLE && !m_axi_wvalid) fifo_read_rrdata_enable = 1'b1;
		else if(w_state == W_HOLD_W_DATA && m_axi_wvalid && m_axi_wready) fifo_read_rrdata_enable = 1'b1;  
	end 
end
end

always_comb begin
fifo_write_rrdata_enable = 1'b0;
if(m_axi_rvalid && m_axi_rready && FIFO_DATA_EXIST) begin
	if(num_aw_accepted>0) begin
		if(!fifo_rrdata_empty && !fifo_rrdata_full)fifo_write_rrdata_enable = 1'b1;
		else if(fifo_rrdata_empty) begin
			if(m_axi_wvalid && !m_axi_wready) fifo_write_rrdata_enable = 1'b1;
			else if(!m_axi_wvalid) begin
				if(w_state == W_WAIT_FIFO_POP) fifo_write_rrdata_enable = 1'b1;
			end
		end
	end
	else begin
		fifo_write_rrdata_enable = 1'b1;
	end
end 
end

//generate FIFO:------------------------------------------------------------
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
	)fifo_arrequest_reserved_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_arrequest_reserved_enable),
					.read_enable(fifo_read_arrequest_reserved_enable),
					.write_data(fifo_arrequest_reserved_in),
					.read_data(fifo_arrequest_reserved_out),
					.fifo_full(fifo_arrequest_reserved_full),
					.fifo_empty(fifo_arrequest_reserved_empty)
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
	/*fifo #(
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
	);	*/

end
else begin: gen_no_request_fifo
//arrequest:
assign fifo_arrequest_out = '0;
assign fifo_arrequest_full = 1'b1;
assign fifo_arrequest_empty = 1'b1;

//arrequest_reserved:
assign fifo_arrequest_reserved_out = '0;
assign fifo_arrequest_reserved_full = 1'b1;
assign fifo_arrequest_reserved_empty = 1'b1;

//awrequest:
assign fifo_awrequest_out = '0;
assign fifo_awrequest_full = 1'b1;
assign fifo_awrequest_empty = 1'b1;
end
endgenerate
 

/*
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
*/

always_ff @(posedge clock or negedge reset_n) begin
    if (!reset_n) begin

		// CPU command
		cpu_cmd_ready <= 1'b1;
		cpu_cmd_result_valid<=1'b0;
		cpu_cmd_result<=1'b0;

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
		
		//state
		ar_state<=AR_IDLE;
		//aw_state<=IDLE;
		r_state<=R_IDLE;
		w_state<=W_IDLE;

		//Read and write lane management
		write_outs_counter<='0;
		read_outs_counter<='0;

		arrequest_current<='0;

		//temp variables when reserving ar request
					cpu_cmd_src_addr_temp <= '0;
					src_addr_block_position_temp <= '0;
					end_araddr_temp <= '0;
					num_ar_burst_temp<='0;	
					num_ar_counter <='0;
				num_ar_accepted<='0;

		//read state
		rdata_beat_counter<='0;


    end

	 else begin
		
		case(ar_state)

		AR_IDLE: begin
			//------------------------------------------------------------
			/*
			if(fifo_arrequest_empty) begin //if no more request in fifo
				if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin //if cpu request comes this cycle
					if(m_axi_arvalid) begin //if there is still 1 pending request
						if(m_axi_arready) begin
							//ar_valid = 1 next cycle first request,
							//if num_read_burst >1, push from the second request into fifo in state reserve request
						end
						else if(!m_axi_arready) begin
							ar_state<= RESERVE_REQUEST;
							//keep the arvalid = 1
							//push from the first request into fifo in state reserve request
						end
					end
					else if(!m_axi_arvalid) begin//if no request left  
						if(m_axi_arready) begin
							//ar_valid= 1 next cycle first request,
							//if num_read_burst >1, push from the second request into fifo in state reserve request
						end
						else if(!m_axi_arready) begin
							//ar_valid= 1 next cycle first request,
							//if num_read_burst >1, push from the second request into fifo in state reserve request
						end
				end
				else begin //if no cpu request comes this cycle
					if(m_axi_arvalid) begin //if there is still 1 pending request
						if(m_axi_arready) begin
							//ar_valid = 0 next cycle
							//stay in IDLE
						end
						else if(!m_axi_arready) begin
							//keep the arvalid = 1, 
							//stay in IDLE
						end
					end
					else if(!m_axi_arvalid) begin//if no request left  
						if(m_axi_arready) begin
							//do nothing, wait for next cpu request
							////stay in IDLE
						end
						else if(!m_axi_arready) begin
							//do nothing, wait for next cpu request
							////stay in IDLE
						end
				end
			end


			else if(!fifo_arrequest_empty) begin
				if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin //if cpu request comes this cycle
					if(m_axi_arvalid) begin //if there is a pending request
						if(m_axi_arready) begin
							//go to pop_data_state to get the pop data
							//also push from the first request into fifo
						end
						else if(!m_axi_arready) begin
							ar_state<= RESERVE_REQUEST;
							//keep the arvalid = 1
							//push from the first request into fifo 
						end
					end
					else if(!m_axi_arvalid) begin//if no request left  
						if(m_axi_arready) begin
							//go to pop_data_state to get the pop data
							//also push from the first request into fifo
						end
						else if(!m_axi_arready) begin
							//go to pop_data_state to get the pop data
							//also push from the first request into fifo
						end
				end
				else begin //if no cpu request comes this cycle
					if(m_axi_arvalid) begin //if there is still 1 pending request
						if(m_axi_arready) begin
							//go to pop_data_state to get the pop data
						end
						else if(!m_axi_arready) begin
							//keep the arvalid = 1 
							//stay in IDLE
						end
					end
					else if(!m_axi_arvalid) begin//if no request left  
						if(m_axi_arready) begin
							//go to pop_data_state to get the pop data
						end
						else if(!m_axi_arready) begin
							//go to pop_data_state to get the pop data
						end
					end
				end
			end
			*/
//------------------------------------------------------------
			if(!FIFO_REQUEST_EXIST) begin
				if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin
					m_axi_arvalid<=1'b1;
					m_axi_araddr <= cpu_cmd_src_addr;
					m_axi_arsize<=MAX_SIZE;
					m_axi_arlen<= (cpu_cmd_byte_count/WSTRB_WIDTH)-1;	
					read_outs_counter <= read_outs_counter + 1;		
				
				end
				
				else if(m_axi_arvalid && m_axi_arready) begin
					arrequest_current<= '{ 
					addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
					burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
					};
					m_axi_arvalid<=1'b0;
				
				end
			
			end

			else if(fifo_arrequest_empty) begin //if no more request in fifo
				if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin //if cpu request comes this cycle
					cpu_cmd_src_addr_temp <= cpu_cmd_src_addr;
					src_addr_block_position_temp <= src_addr_block_position;
					end_araddr_temp <= end_araddr;
					num_ar_burst_temp<=num_ar_burst;	
					read_outs_counter <= read_outs_counter + num_ar_burst;
					if(m_axi_arvalid && !m_axi_arready) begin
							
							//keep the arvalid = 1, the old request data
							//push from the first request into fifo in state reserve request
							ar_state<= AR_RESERVE_REQUEST;
							num_ar_counter <=0;

					end
					else begin
						if(m_axi_arvalid && m_axi_arready) begin 
							num_ar_accepted<=num_ar_accepted+1;
							if(num_ar_accepted==0)arrequest_current<= '{ 
							addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
							burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
							};
						end
						//ar_valid = 1 next cycle first request,
						//if num_ar_burst >1, push from the second request into fifo in state reserve request
						ar_state<=AR_IDLE;
						m_axi_arvalid<=1'b1;
						m_axi_araddr <= cpu_cmd_src_addr;
						m_axi_arsize<=MAX_SIZE;
						m_axi_arlen<= (cpu_cmd_byte_count/WSTRB_WIDTH)-1; 

						if(num_ar_burst>1) begin
						
							m_axi_arlen<= ((($floor(cpu_cmd_src_addr/4096)+1)*4096 - cpu_cmd_src_addr) /WSTRB_WIDTH) -1; 
							num_ar_counter <=1;
							ar_state<=AR_RESERVE_REQUEST;
						end
					end

				end
				else begin //if no cpu request comes this cycle
					if(m_axi_arvalid && m_axi_arready) begin //if there is still 1 pending request
							if(num_ar_accepted==0)arrequest_current<= '{ 
							addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
							burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
							}; 
							num_ar_accepted<=num_ar_accepted+1;
							m_axi_arvalid<=1'b0;
							//ar_valid = 0 next cycle
							//stay in IDLE
						
					end
					//else begin
							//do nothing, wait for next cpu request
							////stay in IDLE
					//end
				end

			end


			else if(!fifo_arrequest_empty) begin

				if(cpu_cmd_valid && cpu_cmd_ready && !exceed_max_burst) begin //if cpu request comes this cycle
					src_addr_block_position_temp <= src_addr_block_position;
					end_araddr_temp <= end_araddr;
					num_ar_burst_temp<=num_ar_burst;
					num_ar_counter <=0;					
					ar_state<= AR_RESERVE_REQUEST;
					//push from the first request into fifo
					if(m_axi_arvalid && !m_axi_arready) begin //if there is a pending request
							//keep the arvalid = 1, the old request data
							
					end
					else begin
						if(m_axi_arvalid && m_axi_arready) begin
							num_ar_accepted<=num_ar_accepted+1;
							if(num_ar_accepted==0)arrequest_current<= '{ 
							addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
							burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
							};
							
						end
						//go to pop_data_state to get the pop data
						m_axi_arvalid<=1'b0;
						ar_state<= AR_WAIT_FIFO_POP;
						ar_next_state<=AR_RESERVE_REQUEST;		
					end
				end
				else begin //if no cpu request comes this cycle
					if(m_axi_arvalid && !m_axi_arready) begin //if there is still 1 pending request
							//DO NOTHING
							//keep the arvalid = 1, the old request data 
							//stay in IDLE
					end
					else begin 
						if(m_axi_arvalid && m_axi_arready) begin 
							num_ar_accepted<=num_ar_accepted+1;
							if(num_ar_accepted==0)arrequest_current<= '{ 
							addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
							burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
							};
						end
						//go to pop_data_state to get the pop data
						m_axi_arvalid<=1'b0;
						ar_state<=AR_WAIT_FIFO_POP;
						ar_next_state<=AR_IDLE;
					end

				end
			end
		end

//------------------------------------------------------------				
		AR_RESERVE_REQUEST: begin

			num_ar_counter<=num_ar_counter+1;
			if(fifo_arrequest_empty) begin
				if(m_axi_arvalid&&!m_axi_arready) begin
						//hold arvalid, do nothing
				end
				else begin
					if(m_axi_arvalid && m_axi_arready) begin
						num_ar_accepted<=num_ar_accepted+1;
						if(num_ar_accepted==0)arrequest_current<= '{ 
						addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
						burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
						};
					end
					m_axi_arvalid<=1'b1;
					m_axi_arsize<=MAX_SIZE;

					if(num_ar_counter==0)begin
						if(num_ar_burst_temp==1)  m_axi_arlen<=(cpu_cmd_byte_count/WSTRB_WIDTH)-1;
						else if(num_ar_burst_temp>1) m_axi_arlen<= ((($floor(cpu_cmd_src_addr_temp/4096)+1)*4096 - cpu_cmd_src_addr_temp) /WSTRB_WIDTH) -1; 
						m_axi_araddr <=cpu_cmd_src_addr_temp;
					end
					else begin
						m_axi_arlen<= 4096/WSTRB_WIDTH -1'd1;//send whole block
						m_axi_araddr <= 4096 * (src_addr_block_position_temp+num_ar_counter);
						if(num_ar_counter==num_ar_burst_temp-1) m_axi_arlen<= $ceil((end_addr_temp-(4096 * (src_addr_block_position_temp+num_ar_counter)))/WSTRB_WIDTH) -1'd1;//send last address - closest lower multiple of 4096
					end
					
				end
			end
			else if(!fifo_arrequest_empty) begin
				if(m_axi_arvalid&&!m_axi_arready) begin
						//hold arvalid, do nothing
				end	
				else begin
					if(m_axi_arvalid && m_axi_arready) begin 
						m_axi_arvalid<=1'b0;
						num_ar_accepted<=num_ar_accepted+1;
						if(num_ar_accepted==0)arrequest_current<= '{ 
						addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
						burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
						};
					end
					ar_state <= AR_WAIT_FIFO_POP;
					ar_next_state<=AR_RESERVE_REQUEST;
				end							
			end
			
			if(num_ar_counter==num_ar_burst_temp-1) begin
					ar_state<=AR_IDLE;
			end
		end
		
		AR_WAIT_FIFO_POP: begin //if fifo takes more cycles to return back data, just add counter to count cycles
			num_ar_counter<=num_ar_counter+1;
			ar_state<=ar_next_state;			
			m_axi_arvalid<=1'b1;
			m_axi_araddr<=fifo_arrequest_out.addr;
			m_axi_arlen<=fifo_arrequest_out.len;
			m_axi_arsize<=fifo_arrequest_out.size;
			m_axi_arburst<=fifo_arrequest_out.burst;
			m_axi_arid<=fifo_arrequest_out.id;
			m_axi_arprot<=fifo_arrequest_out.prot;	
			if(num_ar_counter==num_ar_burst_temp-1) ar_state<=AR_IDLE;
		end

		
		endcase

		case(r_state)
		R_IDLE: begin
			if(num_ar_accepted>0) begin
				if(m_axi_rvalid && m_axi_rready) begin
					rdata_beat_counter<=rdata_beat_counter+1;
					if(m_axi_rlast) begin
						if(rdata_beat_counter != arrequest_current.len) begin 
						
						end//error
						else begin 
							rdata_beat_counter<='0;
							r_state<= R_WAIT_FIFO_POP;
							num_ar_accepted<=num_ar_accepted-1;
							read_outs_counter<=read_outs_counter-1;	
						end
					end
					if(m_axi_wvalid && m_axi_wready) begin
					
					end
				end
			end
		
		
		end
	
		R_WAIT_FIFO_POP: begin
			r_state<= R_IDLE;
			if(num_ar_accepted>0) arrequest_current<= fifo_arrequest_reserved_out;
		
		end
		
		endcase
		
		//case(aw_state): 

		
		
				
		//endcase
	
		case(w_state) 

		W_IDLE: begin
			if(num_aw_accepted>0) begin
				if(!fifo_rrdata_empty) begin
					w_state<=W_WAIT_FIFO_POP;
				end
				else if(m_axi_rvalid && m_axi_rready) begin
					m_axi_wvalid <=1'b1;
					m_axi_wdata<= m_axi_rdata;
					w_state<=W_HOLD_W_DATA;
				end
			end
		end

		W_HOLD_W_DATA: begin
			if(m_axi_wvalid && m_axi_wready) begin
				m_axi_wvalid <=1'b0;
				w_state<=W_IDLE;
				if(!fifo_rrdata_empty) begin
					w_state<=W_WAIT_FIFO_POP;
				end
				else if(fifo_rrdata_empty) begin
					if(m_axi_rvalid && m_axi_rready) begin
						m_axi_wvalid <=1'b1;
						m_axi_wdata<= m_axi_rdata;
						w_state<=W_HOLD_W_DATA;
					end
				end
			end
		end
		
		W_WAIT_FIFO_POP: begin
			w_state<=W_HOLD_W_DATA;
			m_axi_wvalid <=1'b1;
			m_axi_wdata<=fifo_rrdata_out;
		
		end
		
		
		endcase
	


	end




end	 


	 
	 
endmodule