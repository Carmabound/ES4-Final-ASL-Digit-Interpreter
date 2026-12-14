// ROM loaded from a .mem file (hex, one number per line).
// Like the ROM prelab: give it an address, the data comes out on the next clock.
module rom #(
    parameter WORD_SIZE  = 8,
    parameter N_WORDS    = 16,
    parameter ADDR_WIDTH = 4,
    parameter FILE       = ""
) (
    input  logic                    clk,
    input  logic [ADDR_WIDTH - 1:0] r_addr,
    output logic [WORD_SIZE - 1:0]  r_data
);

    logic [WORD_SIZE - 1:0] mem [0:N_WORDS - 1];

    initial if (FILE != "") $readmemh(FILE, mem);   // guard: yosys also builds the unused default copy

    always @(posedge clk) begin
        r_data <= mem[r_addr];
    end
endmodule
