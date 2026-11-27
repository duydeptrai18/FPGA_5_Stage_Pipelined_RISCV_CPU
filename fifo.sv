/*
 * A write advances write_position. A read advances read_position.
 * A write alone increments size, and a read alone decrements size.
 * A simultaneous read and write leaves size unchanged.
 * Each pointer wraps to zero after accessing the last entry.
 * read_data holds its previous value until a read is accepted.
 * An empty FIFO blocks reads. A full FIFO accepts a write only
 * when a read is also accepted in the same cycle.
 */

module fifo #(
    parameter int FIFO_DEPTH     = 16,
    parameter int FIFO_DATA_SIZE = 32,

    localparam int PTR_WIDTH  = (FIFO_DEPTH > 1) ? $clog2(FIFO_DEPTH) : 1,
    localparam int SIZE_WIDTH = $clog2(FIFO_DEPTH + 1),
    localparam logic [FIFO_DATA_SIZE-1:0] RX_DEFAULT_DATA = '0
)(
    input  logic                      clock,
    input  logic                      reset_n,
    input  logic                      write_enable,
    input  logic                      read_enable,
    input  logic [FIFO_DATA_SIZE-1:0] write_data,
    output logic [FIFO_DATA_SIZE-1:0] read_data,
    output logic                      fifo_full,
    output logic                      fifo_empty
);

logic [SIZE_WIDTH-1:0]     size;
logic [FIFO_DATA_SIZE-1:0] memory [0:FIFO_DEPTH-1];
logic [PTR_WIDTH-1:0]      write_position;
logic [PTR_WIDTH-1:0]      read_position;
logic                      safe_read_enable;
logic                      safe_write_enable;

assign fifo_full  = (size == FIFO_DEPTH);
assign fifo_empty = (size == '0);

assign safe_read_enable  = read_enable & !fifo_empty;
assign safe_write_enable = write_enable & (!fifo_full | safe_read_enable);

always_ff @(posedge clock or negedge reset_n) begin
  if (!reset_n) begin
		// Resetting size to zero blocks reads until data is written.
		size           <= '0;
		write_position <= '0;
		read_position  <= '0;
		read_data      <= RX_DEFAULT_DATA;
  end 
  
  else begin
		if (safe_write_enable & !safe_read_enable)
			 size <= size + 1'b1;
		else if (!safe_write_enable & safe_read_enable)
			 size <= size - 1'b1;

		if (safe_write_enable) begin
			 memory[write_position] <= write_data;
			 if (write_position != FIFO_DEPTH - 1)
				  write_position <= write_position + 1'b1;
			 else
				  write_position <= '0;
		end

		if (safe_read_enable) begin
			 read_data <= memory[read_position];
			 if (read_position != FIFO_DEPTH - 1)
				  read_position <= read_position + 1'b1;
			 else
				  read_position <= '0;
		end
  end
end

endmodule