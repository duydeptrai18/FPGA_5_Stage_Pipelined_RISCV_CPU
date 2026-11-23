module dma_slow_dma_data_memory_tb;
	reg        clock;
	reg        reset_n;

	reg        cpu_request_valid;
	reg [9:0]  cpu_source_start_address;
	reg [9:0]  cpu_destination_start_address;
	reg [3:0]  cpu_beat_count;

	// DUT drives these signals
	// From Memory
	wire [31:0] memory_dma_read_data;
	wire        memory_dma_ready;
	wire        memory_dma_valid;
	wire        memory_dma_write_ready;

	// To Memory
	wire        dma_memory_request_valid;
	wire [1:0]  dma_memory_request;
	wire [9:0]  dma_memory_start_address;
	wire [3:0]  dma_memory_beat_count;
	wire [31:0] dma_memory_write_data;
	wire        dma_memory_write_data_valid;
	wire        dma_memory_write_ready;

	wire        dma_cpu_command_ready;
	wire        dma_memory_read_data_ready;
	integer errors;
	

localparam MEMORY_IDLE             = 2'b00;
localparam MEMORY_READ_PROCESSING  = 2'b01;
localparam MEMORY_WRITE_PROCESSING = 2'b10;
localparam MEMORY_FINISH           = 2'b11;

//dma_memory_request
localparam REQUEST_NOTHING = 2'b00;
localparam READ = 2'b01;
localparam WRITE = 2'b10;

//dma state
localparam DMA_IDLE = 3'd0;//State for waiting to take load or store request from CPU
localparam DMA_START_READ = 3'd1;//State to indicate the start of a new request
localparam DMA_WAIT_MEMORY_READ = 3'd2;//State to wait for memory to present the requested data
localparam DMA_START_WRITE = 3'd3;
localparam DMA_WAIT_MEMORY_WRITE = 3'd4;
localparam DMA_FINISH = 3'd5;//State to indicate the finish of a request

localparam MEMORY_PROCESSING_CYCLES = 3'd3;
localparam DEFAULT_VALUE = 32'hFFFFFFFF;
	
dma dma_dut (
    .clock                      (clock),
    .reset_n                    (reset_n),

	 // From CPU
    .cpu_request_valid          (cpu_request_valid),
    .cpu_source_start_address   (cpu_source_start_address),
    .cpu_destination_start_address(cpu_destination_start_address),
    .cpu_beat_count             (cpu_beat_count),

	 // From Memory
    .memory_dma_read_data           (memory_dma_read_data),
    .memory_dma_ready               (memory_dma_ready),
    .memory_dma_valid               (memory_dma_valid),
    .memory_dma_write_ready         (memory_dma_write_ready),

	 // To DMA
    .dma_memory_request_valid       (dma_memory_request_valid),
    .dma_memory_request             (dma_memory_request),
    .dma_memory_start_address       (dma_memory_start_address),
    .dma_memory_beat_count          (dma_memory_beat_count),
    .dma_memory_write_data          (dma_memory_write_data),
    .dma_memory_write_data_valid    (dma_memory_write_data_valid),
    .dma_memory_write_ready         (dma_memory_write_ready),

    .dma_cpu_command_ready      (dma_cpu_command_ready),
    .dma_memory_read_data_ready (dma_memory_read_data_ready)
);

//task name change: check_counter -> check_memory_counter, check_counter_beat -> check_dma_counter_beat , check_memory->check_dma_memory

slow_dma_data_memory slow_dma_data_memory_dut (
    .clock(clock),
    .reset_n(reset_n),

    // From DMA
    .dma_memory_request_valid			(dma_memory_request_valid),
    .dma_memory_request					(dma_memory_request),
    .dma_memory_start_address			(dma_memory_start_address),
    .dma_memory_beat_count				(dma_memory_beat_count),
    .dma_memory_write_data				(dma_memory_write_data),
    .dma_memory_write_data_valid		(dma_memory_write_data_valid),
    .dma_memory_read_data_ready		(dma_memory_read_data_ready),
    .dma_memory_write_ready			(dma_memory_write_ready),

    // To DMA
    .memory_dma_ready					(memory_dma_ready),
    .memory_dma_valid					(memory_dma_valid),
    .memory_dma_write_ready			(memory_dma_write_ready),
    .memory_dma_read_data				(memory_dma_read_data)
);
`include "dma_memory_tasks.vh"

task cpu_request_and_check;

	input        test_cpu_request_valid;
	input [9:0]  test_cpu_source_start_address;
	input [9:0]  test_cpu_destination_start_address;
	input [3:0]  test_cpu_beat_count;
	
	begin
		@(negedge clock);
		#1;	
		cpu_request_valid=test_cpu_request_valid;
		cpu_source_start_address=test_cpu_source_start_address;
		cpu_destination_start_address=test_cpu_destination_start_address;
		cpu_beat_count=test_cpu_beat_count;
		
		$display("dma and memory in idle, cpu setting up the requets this cycle");
		
		$display("dma In idle state, cpu setting request right now");
		check_dma_state(DMA_IDLE);
		check_dma_memory_request_valid(1'd0);
		check_dma_memory_request(REQUEST_NOTHING);
		check_dma_memory_start_address(10'd0);
		check_dma_memory_beat_count(4'd0);
		check_dma_memory_write_data(DEFAULT_VALUE);
		check_dma_memory_write_data_valid(1'd0);
		check_dma_cpu_command_ready(1'd1);
		check_dma_memory_read_data_ready(1'd0);
		check_counter_beat(4'd0);		
	
		$display("Memory in idle, cpu setting up request");
	   check_memory_counter_beat(4'd0);
		check_memory_state(IDLE);
		check_memory_dma_ready(1'b1);
		check_memory_dma_valid(1'b0);
		check_memory_dma_write_ready(1'b0);
		check_memory_dma_read_data(32'd0);
		check_temp_address(10'd0);
		check_temp_write_data(32'd0);		
	
		@(posedge clock);
		#1;
		cpu_request_valid = 1'd0;
		$display("dma is requesting this cycle, memory still in idle sees the request");	
		
		if(test_cpu_request_valid == 1'd1) begin
		
				$display("dma in first cycle of START_READ now");
				check_dma_state(DMA_START_READ);
				check_dma_memory_request_valid(1'd1);
				check_dma_memory_request(READ);
				check_dma_memory_start_address(test_cpu_source_start_address);
				check_dma_memory_beat_count(test_cpu_beat_count);
				check_dma_memory_write_data(DEFAULT_VALUE);
				check_dma_memory_write_data_valid(1'd0);
				check_dma_cpu_command_ready(1'd0);
				check_dma_memory_read_data_ready(1'd0);
				check_dma_counter_beat(4'd0);		
		
				$display("Memory in idle, cpu setting up request");
				check_memory_counter_beat(4'd0);
				check_memory_state(MEMORY_IDLE);
				check_memory_dma_ready(1'b1);
				check_memory_dma_valid(1'b0);
				check_memory_dma_write_ready(1'b0);
				check_memory_dma_read_data(32'd0);
				check_temp_address(10'd0);
				check_temp_write_data(32'd0);			
		
				@(posedge clock);
				#1;	
				
				$display("memory accepts the dma request this cycle, first cycle of read processing");
				
				for(j=0;j<test_cpu_beat_count;j=j+1) begin
				
					for(i=0;i<MEMORY_PROCESSING_CYCLES;i=i+1) begin
						$display("dma in WAIT_MEMORY_READ now waiting for memory to send back data, j:%0d, i:%0d",j,i);
						check_dma_state(DMA_WAIT_MEMORY_READ);
						check_dma_memory_request_valid(1'd0);
						check_dma_memory_request(READ);
						check_dma_memory_start_address(test_cpu_source_start_address);
						check_dma_memory_beat_count(test_cpu_beat_count);
						check_dma_memory_write_data(DEFAULT_VALUE);
						check_dma_memory_write_data_valid(1'd0);
						check_dma_cpu_command_ready(1'd0);
						check_dma_memory_read_data_ready(1'd1);
						check_dma_counter_beat(j);						
						
						$display("memory processing the read request,TEST: j:%0d, i:%0d",j,i);
						check_memory_counter_beat(j);
						check_memory_state(MEMORY_READ_PROCESSING);
						check_memory_dma_ready(1'b0);
						check_memory_dma_valid(1'b0);
						check_memory_dma_write_ready(1'b0);
						if(j==0)check_memory_dma_read_data(32'd0);
						else if(j>0)check_memory_dma_read_data(expected_read_data[(32* (j-1) ) +: 32]);//check last hold value
						check_temp_address(test_dma_memory_start_address+4*j);
						check_temp_write_data(32'd0);		

						@(posedge clock);
						#1;
						if(i== MEMORY_PROCESSING_CYCLES-1) begin
							$display("Handshake happen this cycle, j:%0d",j);
							$display("Memory display read data this first cycle j:%0d",j);
							check_memory_counter(MEMORY_PROCESSING_CYCLES);
							check_memory_counter_beat(j);
							check_memory_state(READ_PROCESSING);
							check_memory_dma_ready(1'b0);
							check_memory_dma_valid(1'b1);
							check_memory_dma_write_ready(1'b0);
							check_memory_dma_read_data(expected_read_data[(32*j) +: 32]);
							check_temp_address(test_dma_memory_start_address+4*j);
							check_temp_write_data(32'd0);
							
							$display("dma in WAIT_MEMORY_READ still waiting for memory see memory_dma_valid this cycle and have its read ready flag on, j:%0d, i:%0d",j,i);
							check_dma_state(DMA_WAIT_MEMORY_READ);
							check_dma_memory_request_valid(1'd0);
							check_dma_memory_request(READ);
							check_dma_memory_start_address(test_cpu_source_start_address);
							check_dma_memory_beat_count(test_cpu_beat_count);
							check_dma_memory_write_data(DEFAULT_VALUE);
							check_dma_memory_write_data_valid(1'd0);
							check_dma_cpu_command_ready(1'd0);
							check_dma_memory_read_data_ready(1'd1);
							check_dma_counter_beat(j);
							
							@(posedge clock);
							#1;
							
							if(j==test_cpu_beat_count-4'd1) begin
								$display("Memory is in first cycle of finish after read processing, j:%0d",j);
								check_counter(4'd0);
								check_memory_counter_beat(4'd0);
								check_memory_state(MEMORY_FINISH);
								check_memory_dma_ready(1'b0);
								check_memory_dma_valid(1'b0);
								check_memory_dma_write_ready(1'b0);
								check_memory_dma_read_data(expected_read_data[(32*j) +: 32]);
								check_temp_address(10'd0);
								check_temp_write_data(32'd0);
								
								$display("dma in first cycle of START_WRITE after receiving last beat in WAIT_MEMORY_READ");
								check_dma_state(DMA_START_WRITE);
								check_dma_memory_request_valid(1'd0);
								check_dma_memory_request(READ);
								check_dma_memory_start_address(test_cpu_source_start_address);
								check_dma_memory_beat_count(test_cpu_beat_count);
								check_dma_memory_write_data(DEFAULT_VALUE);
								check_dma_memory_write_data_valid(1'd0);
								check_dma_cpu_command_ready(1'd0);
								check_dma_memory_read_data_ready(1'd0);
								check_memory(j,j);
								check_dma_counter_beat(0);	
							end
							else if(j<test_cpu_beat_count-4'd1) begin
								$display("Memory starts new read cycle j:%0d", j);
								check_counter(4'd0);
								check_memory_counter_beat(j+1);
								check_memory_state(MEMORY_READ_PROCESSING);
								check_memory_dma_ready(1'b0);
								check_memory_dma_valid(1'b0);
								check_memory_dma_write_ready(1'b0);
								check_memory_dma_read_data(expected_read_data[(32*j) +: 32]);
								check_temp_address(test_dma_memory_start_address + 4*(j+1));
								check_temp_write_data(32'd0);
								
								$display("dma in WAIT_MEMORY_READ just receive data this cycle");
								check_dma_state(WAIT_MEMORY_READ);
								check_dma_memory_request_valid(1'd0);
								check_dma_memory_request(READ);
								check_dma_memory_start_address(test_cpu_source_start_address);
								check_dma_memory_beat_count(test_cpu_beat_count);
								check_dma_memory_write_data(DEFAULT_VALUE);
								check_dma_memory_write_data_valid(1'd0);
								check_dma_cpu_command_ready(1'd0);
								check_dma_memory_read_data_ready(1'd1);
								check_memory(j,j);
								check_dma_counter_beat(j+1);	
							end	
							
						
						end
						else if(i < MEMORY_PROCESSING_CYCLES-1 ) begin
						
						
						
						end


					end
					
				end
				
				@(posedge clock);
				#1;			
					$display("Handshake for write request happent this cycle");
					$display("dma request to write first time this cycle, Memory in first cycle of Idle after getting back from finish");
					$display("Check memory");
					check_memory_counter(4'd0);
					check_memory_counter_beat(4'd0);
					check_memory_state(MEMORY_IDLE);
					check_memory_dma_ready(1'd1);
					check_memory_dma_valid(1'b0);
					check_memory_dma_write_ready(1'b0);
					check_memory_dma_read_data(32'd0);
					check_temp_address(10'd0);
					check_temp_write_data(32'd0);	
				
					$display("Check dma");
					check_dma_state(DMA_START_WRITE);
					check_dma_memory_request_valid(1'd1);
					check_dma_memory_request(WRITE);
					check_dma_memory_start_address(test_cpu_destination_start_address);
					check_dma_memory_beat_count(test_cpu_beat_count);
					check_dma_memory_write_data(//first write data);// because first j = 0
					check_dma_memory_write_data_valid(1'd0);
					check_dma_cpu_command_ready(1'd0);
					check_dma_memory_read_data_ready(1'd0);
					check_counter_beat(4'd0);	
			
				@(posedge clock);
				#1;
				$display("Memory is in the first cycle of write processing, and dma is in first cycle of wait memory write");
				for(j=0;j<test_cpu_beat_count;j=j+1) begin
				
					for(i=0;i<MEMORY_PROCESSING_CYCLES;i=i+1) begin
						$display("Memory processing the write request,TEST: j:%0d, i:%0d",j,i);
						check_memory_counter_beat(j);
						check_memory_state(WRITE_PROCESSING);
						check_memory_dma_ready(1'b0);
						check_memory_dma_valid(1'b0);
						check_memory_dma_write_ready(1'b0);
						check_temp_address(test_dma_memory_start_address+4*j);
						check_temp_write_data(test_dma_memory_write_data[(32*j) +: 32]);						
	
						$display("dma in WAIT_MEMORY_WRITE now waiting for memory to finishing writing data");
						check_dma_state(DMA_WAIT_MEMORY_WRITE);
						check_dma_memory_request_valid(1'd0);
						check_dma_memory_request(WRITE);
						check_dma_memory_start_address(test_cpu_destination_start_address);
						check_dma_memory_beat_count(test_cpu_beat_count);
						check_dma_memory_write_data(j);
						check_dma_memory_write_data_valid(1'd0);
						check_dma_cpu_command_ready(1'd0);
						check_dma_memory_read_data_ready(1'd0);
						check_counter_beat(j);	
						check_dma_memory_write_ready(1'b1);
						
						@(posedge clock);
						#1;	
						if(i == MEMORY_PROCESSING_CYCLES - 1) begin		
							$display("Handshake write completion happens this cycle");
							$display("Memory display valid when finishing writing this cycle j:%0d",j);
							check_counter(MEMORY_PROCESSING_CYCLES);
							check_memory_counter_beat(j);
							check_memory_state(WRITE_PROCESSING);
							check_memory_dma_ready(1'b0);
							check_memory_dma_valid(1'b1);
							check_memory_dma_write_ready(1'b0);
							check_temp_address(test_dma_memory_start_address+4*j);
							check_temp_write_data(test_dma_memory_write_data[(32*j) +: 32]);

							$display("dma in WAIT_MEMORY_WRITE now see memory display valid this cycle");
							check_dma_state(DMA_WAIT_MEMORY_WRITE);
							check_dma_memory_request_valid(1'd0);
							check_dma_memory_request(WRITE);
							check_dma_memory_start_address(test_cpu_destination_start_address);
							check_dma_memory_beat_count(test_cpu_beat_count);
							check_dma_memory_write_data(j);
							check_dma_memory_write_data_valid(1'd0);
							check_dma_cpu_command_ready(1'd0);
							check_dma_memory_read_data_ready(1'd0);
							check_counter_beat(j);	
							check_dma_memory_write_ready(1'b1);						
							
							@(posedge clock);
							#1;
							
							if(j==test_cpu_beat_count-4'd1) begin
								$display("Memory is in first cycle of finish after write processing, j:%0d",j);
								check_memory_counter(4'd0);
								check_memory_counter_beat(4'd0);
								check_memory_state(FINISH);
								check_memory_dma_ready(1'b0);
								check_memory_dma_valid(1'b0);
								check_memory_dma_write_ready(1'b0);
								check_temp_address(10'd0);
								check_temp_write_data(32'd0);
								
								$display("dma in first cycle of FINISH after memory write last beat");
								check_dma_state(DMA_FINISH);
								check_dma_memory_request_valid(1'd0);
								check_dma_memory_request(WRITE);
								check_dma_memory_start_address(test_cpu_destination_start_address);
								check_dma_memory_beat_count(test_cpu_beat_count);
								check_dma_memory_write_data(32'd0);
								check_dma_memory_write_data_valid(1'd0);
								check_dma_cpu_command_ready(1'd0);
								check_dma_memory_read_data_ready(1'd0);
								check_counter_beat(4'd0);			
								check_dma_memory_write_ready(1'b0);							
							end
							
							$display("dma in WAIT_MEMORY_WRITE having new write data first cycle");
							check_dma_state(DMA_WAIT_MEMORY_WRITE);
							check_dma_memory_request_valid(1'd0);
							check_dma_memory_request(WRITE);
							check_dma_memory_start_address(test_cpu_destination_start_address);
							check_dma_memory_beat_count(test_cpu_beat_count);
							check_dma_memory_write_data(j+1);//
							check_dma_memory_write_data_valid(1'd1);
							check_dma_cpu_command_ready(1'd0);
							check_dma_memory_read_data_ready(1'd0);
							check_dma_counter_beat(j+1);	
							check_dma_memory_write_ready(1'b1);	
							
							$display("memory waiting for dma to present new write data see the write valid this cycle: j:%0d",j);
							check_memory_counter_beat(j);
							check_memory_state(MEMORY_WRITE_PROCESSING);
							check_memory_dma_ready(1'b0);
							check_memory_dma_valid(1'b0);
							check_memory_dma_write_ready(1'b1);
							check_temp_address(test_dma_memory_start_address+4*j);
							check_temp_write_data(test_dma_memory_write_data[(32*j) +: 32]);	
	
							@(posedge clock);
							#1;
							
							if(j==test_cpu_beat_count-4'd1) begin
								$display("Memory is in first cycle of finish after write processing, j:%0d",j);
								check_memory_counter(4'd0);
								check_memory_counter_beat(4'd0);
								check_memory_state(FINISH);
								check_memory_dma_ready(1'b0);
								check_memory_dma_valid(1'b0);
								check_memory_dma_write_ready(1'b0);
								check_temp_address(10'd0);
								check_temp_write_data(32'd0);
								
								$display("dma in first cycle of FINISH after memory write last beat");
								check_dma_state(DMA_FINISH);
								check_dma_memory_request_valid(1'd0);
								check_dma_memory_request(WRITE);
								check_dma_memory_start_address(test_cpu_destination_start_address);
								check_dma_memory_beat_count(test_cpu_beat_count);
								check_dma_memory_write_data(32'd0);
								check_dma_memory_write_data_valid(1'd0);
								check_dma_cpu_command_ready(1'd0);
								check_dma_memory_read_data_ready(1'd0);
								check_counter_beat(4'd0);			
								check_dma_memory_write_ready(1'b0);							
							end
							else if(j<test_cpu_beat_count-4'd1) begin
								$display("Memory starts new write cycle j:%0d", j);
								check_memory_counter(4'd0);
								check_memory_counter_beat(j+1);
								check_memory_state(WRITE_PROCESSING);
								check_memory_dma_ready(1'b0);
								check_memory_dma_valid(1'b0);
								check_memory_dma_write_ready(1'b0);
								check_temp_address(test_dma_memory_start_address + 4*(j+1));
								check_temp_write_data(test_dma_memory_write_data[(32*(j+1)) +: 32]);
							end
							
						end 
						else begin
											
						
						end
						
						
						
					end
					
				end
			
		
		
		end
		
		else begin
		
		
		
		
		
		end
	
	
	
	end
	


endtask


initial begin
	clock = 1'b0;
	forever #5 clock = ~clock;
end

initial begin
    #10000; // 10 us with `timescale 1ns/1ps
    $fatal(1, "TIMEOUT: Simulation did not finish");
end

initial begin
	errors = 0;
	reset_n = 1'b0;
	cpu_request_valid=1'b0;
	cpu_source_start_address=10'd0;
	cpu_destination_start_address=10'd0;
	cpu_beat_count=4'd0;
	
	@(posedge clock);
	#1;
	reset_n = 1'b1;
	
	








end



