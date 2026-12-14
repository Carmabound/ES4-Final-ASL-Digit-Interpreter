
//--------------------------------------------------------------------------------------------------------
// Module  : sd_spi_file_reader
// Type    : synthesizable, IP's top
// Standard: Verilog 2001 (IEEE1364-2001)
// Function: A SDcard reader via SPI.
//           Specify a filename, sd_spi_file_reader will read out file content
//           Support CardType   : SDv1.1 , SDv2  or SDHCv2
//           Support FileSystem : FAT16 or FAT32
//--------------------------------------------------------------------------------------------------------

module sd_spi_file_reader #(
    parameter            MAX_NAME_LEN = 16,             // longest file name accepted, in characters
    parameter            SPI_CLK_DIV  = 16              // SD spi_sck freq = clk freq/(2*SPI_CLK_DIV)
)(
    input  wire       rstn,                             // rstn active-low, 1:working, 0:reset
    input  wire       clk,                              // clock
    // file request (sync with clk)
    input  wire       start,                            // request a file; accepted when ready=1
    input  wire [8*MAX_NAME_LEN-1:0] file_name_in,      // right-aligned string, e.g. "frames.bin"
    input  wire [7:0] file_name_len,                    // number of characters, 1..MAX_NAME_LEN
    output wire       ready,                            // card mounted and waiting for a request
    output reg        file_done,                        // 1-cycle pulse: request finished (check file_found)
    // SDcard spi interface
    output wire       spi_ssn, spi_sck, spi_mosi,
    input  wire       spi_miso,
    // status output (optional for user)
    output wire [1:0] card_type,                        // SDv1, SDv2, SDHCv2 or UNKNOWN
    output wire [3:0] card_stat,                        // show the sdcard initialize status
    output wire [1:0] filesystem_type,                  // FAT16, FAT32 or UNKNOWN
    output wire [2:0] filesystem_stat,                  // show the filesystem initialize status
    output reg        file_found,                       // 0=file not found, 1=file found
    // file content data output (sync with clk)
    output reg        outen,                            // when outen=1, a byte of file content is read out from outbyte
    output reg  [7:0] outbyte                           // a byte of file content
);


initial file_found = 1'b0;
initial {outen,outbyte} = 0;


function  [7:0] toUpperCase;
    input [7:0] in;
begin
    toUpperCase = (in>=8'h61 && in<=8'h7A) ? (in & 8'b11011111) : in;
end
endfunction


// upper-case the requested name, then move its first character to the top byte
wire [8*MAX_NAME_LEN-1:0] name_upper;
genvar k;
generate
    for (k=0; k<MAX_NAME_LEN; k=k+1) begin : convert_fname_to_upper
        assign name_upper[k*8 +: 8] = toUpperCase( file_name_in[k*8 +: 8] );
    end
endgenerate

reg [8*MAX_NAME_LEN-1:0] req_name = 0;   // latched when a request is accepted
reg [7:0]                req_len  = 0;

reg         read_start     = 1'b0;
reg  [31:0] read_sector_no = 0;
wire        read_done;

wire        rvalid;
wire [ 8:0] raddr;
wire [ 7:0] rdata;

reg  [31:0] rootdir_sector = 0;       // rootdir sector number (FAT16 only)
reg  [15:0] rootdir_sectorcount = 0;  // (FAT16 only)

reg  [31:0] curr_cluster = 0;    // current reading cluster number

wire [ 6:0] curr_cluster_fat_offset;
wire [24:0] curr_cluster_fat_no;
assign {curr_cluster_fat_no,curr_cluster_fat_offset} = curr_cluster;

wire [ 7:0] curr_cluster_fat_offset_fat16;
wire [23:0] curr_cluster_fat_no_fat16;
assign {curr_cluster_fat_no_fat16,curr_cluster_fat_offset_fat16} = curr_cluster;

reg  [31:0] target_cluster = 0;           // target cluster number item in FAT32 table
reg  [15:0] target_cluster_fat16 = 16'h0; // target cluster number item in FAT16 table
reg  [ 7:0] cluster_sector_offset=8'h0;   // current sector number in cluster

reg  [31:0] file_cluster = 0;
reg  [31:0] file_size = 0;
reg  [31:0] fptr = 0;          // bytes of the current file delivered so far

reg  [ 7:0] cluster_size = 0;
reg  [31:0] first_fat_sector_no = 0;
reg  [31:0] first_data_sector_no= 0;

reg         search_fat = 1'b0;
reg  [31:0] rootdir_cluster = 0;   // FAT32 root cluster, saved at mount time

// ---- area savings -------------------------------------------------------------
// FAT cluster sizes are always a power of two, so "cluster_size * cluster" is a shift.
// One shared, registered address replaces 8 separate 32x8 multipliers.
function [2:0] log2_8; input [7:0] v;
    log2_8 = v[7]?3'd7: v[6]?3'd6: v[5]?3'd5: v[4]?3'd4: v[3]?3'd3: v[2]?3'd2: v[1]?3'd1: 3'd0;
endfunction
reg  [ 2:0] cluster_shift    = 3'd0;
reg         use_cluster_addr = 1'b0;
reg  [31:0] cluster_lba      = 0;
always @ (posedge clk)
    cluster_lba <= first_data_sector_no + (curr_cluster << cluster_shift) + cluster_sector_offset;
wire [31:0] sector_to_read = use_cluster_addr ? cluster_lba : read_sector_no;


initial file_done = 1'b0;

localparam [2:0] RESET         = 3'd0,
                 SEARCH_MBR    = 3'd1,
                 SEARCH_DBR    = 3'd2,
                 LS_ROOT_FAT16 = 3'd3,
                 LS_ROOT_FAT32 = 3'd4,
                 READ_A_FILE   = 3'd5,
                 DONE          = 3'd6;

reg        [2:0] filesystem_state = RESET;

//enum logic [2:0] {RESET, SEARCH_MBR, SEARCH_DBR, LS_ROOT_FAT16, LS_ROOT_FAT32, READ_A_FILE, DONE} filesystem_state = RESET;

localparam [1:0] UNASSIGNED = 2'd0,
                 UNKNOWN    = 2'd1,
                 FAT16      = 2'd2,
                 FAT32      = 2'd3;

reg        [1:0] filesystem = UNASSIGNED,
                 filesystem_parsed;

//enum logic [1:0] {UNASSIGNED, UNKNOWN, FAT16, FAT32} filesystem=UNASSIGNED, filesystem_parsed;

assign filesystem_type = filesystem;
assign filesystem_stat = filesystem_state;
// DONE is now the idle state: the FSM returns here after mounting and after every file
assign ready  = filesystem_state==DONE && (filesystem==FAT16 || filesystem==FAT32);
wire   accept = ready && start;

// left-align the requested name one byte per clock (finishes long before the first
// directory entry is parsed) instead of a 128-bit variable shifter
reg [7:0] align_cnt = 8'd0;
always @ (posedge clk)
    if(accept) begin
        req_name  <= name_upper;
        align_cnt <= MAX_NAME_LEN - file_name_len;
    end else if(align_cnt != 8'd0) begin
        req_name  <= req_name << 8;
        align_cnt <= align_cnt - 8'd1;
    end




//----------------------------------------------------------------------------------------------------------------------
// loop variables
integer ii, i;



//----------------------------------------------------------------------------------------------------------------------
// store MBR or DBR fields
//----------------------------------------------------------------------------------------------------------------------
// Only the ~26 MBR/DBR bytes the parser actually uses are kept (was a full 512-byte
// array in flip-flops, which used most of the FPGA). Behavior is unchanged.
reg [ 7:0] sc_000 = 8'h0;
reg [ 7:0] sc_00B = 8'h0;
reg [ 7:0] sc_00C = 8'h0;
reg [ 7:0] sc_00D = 8'h0;
reg [ 7:0] sc_00E = 8'h0;
reg [ 7:0] sc_00F = 8'h0;
reg [ 7:0] sc_010 = 8'h0;
reg [ 7:0] sc_011 = 8'h0;
reg [ 7:0] sc_012 = 8'h0;
reg [ 7:0] sc_016 = 8'h0;
reg [ 7:0] sc_017 = 8'h0;
reg [ 7:0] sc_024 = 8'h0;
reg [ 7:0] sc_025 = 8'h0;
reg [ 7:0] sc_026 = 8'h0;
reg [ 7:0] sc_027 = 8'h0;
reg [ 7:0] sc_02C = 8'h0;
reg [ 7:0] sc_02D = 8'h0;
reg [ 7:0] sc_02E = 8'h0;
reg [ 7:0] sc_02F = 8'h0;
reg [ 7:0] sc_056 = 8'h0;
reg [ 7:0] sc_1C6 = 8'h0;
reg [ 7:0] sc_1C7 = 8'h0;
reg [ 7:0] sc_1C8 = 8'h0;
reg [ 7:0] sc_1C9 = 8'h0;
reg [ 7:0] sc_1FE = 8'h0;
reg [ 7:0] sc_1FF = 8'h0;

always @ (posedge clk)
    if(rvalid)
        case(raddr)
            9'h000 : sc_000 <= rdata;
            9'h00B : sc_00B <= rdata;
            9'h00C : sc_00C <= rdata;
            9'h00D : sc_00D <= rdata;
            9'h00E : sc_00E <= rdata;
            9'h00F : sc_00F <= rdata;
            9'h010 : sc_010 <= rdata;
            9'h011 : sc_011 <= rdata;
            9'h012 : sc_012 <= rdata;
            9'h016 : sc_016 <= rdata;
            9'h017 : sc_017 <= rdata;
            9'h024 : sc_024 <= rdata;
            9'h025 : sc_025 <= rdata;
            9'h026 : sc_026 <= rdata;
            9'h027 : sc_027 <= rdata;
            9'h02C : sc_02C <= rdata;
            9'h02D : sc_02D <= rdata;
            9'h02E : sc_02E <= rdata;
            9'h02F : sc_02F <= rdata;
            9'h056 : sc_056 <= rdata;
            9'h1C6 : sc_1C6 <= rdata;
            9'h1C7 : sc_1C7 <= rdata;
            9'h1C8 : sc_1C8 <= rdata;
            9'h1C9 : sc_1C9 <= rdata;
            9'h1FE : sc_1FE <= rdata;
            9'h1FF : sc_1FF <= rdata;
            default : ;
        endcase



//----------------------------------------------------------------------------------------------------------------------
// parse MBR or DBR fields
//----------------------------------------------------------------------------------------------------------------------
wire        is_boot_sector     = ( {sc_1FE,sc_1FF}==16'h55AA );
wire        is_dbr             =    sc_000==8'hEB || sc_000==8'hE9;
wire [31:0] dbr_sector_no      =   {sc_1C9,sc_1C8,sc_1C7,sc_1C6};
wire [15:0] bytes_per_sector   =   {sc_00C,sc_00B};
wire [ 7:0] sector_per_cluster =    sc_00D;
wire [15:0] resv_sectors       =   {sc_00F,sc_00E};
wire [ 7:0] number_of_fat      =    sc_010;
wire [15:0] rootdir_itemcount  =   {sc_012,sc_011};   // root dir item count (FAT16 Only)

reg  [31:0] sectors_per_fat = 0;
reg  [31:0] root_cluster    = 0;

always @ (*) begin    
    sectors_per_fat   = {16'h0, sc_017, sc_016};
    root_cluster      = 0;
    if(sectors_per_fat>0) begin  // FAT16 case
        filesystem_parsed = FAT16;
    end else if(sc_056==8'h32) begin  // FAT32 case
        filesystem_parsed = FAT32;
        sectors_per_fat   = {sc_027,sc_026,sc_025,sc_024};
        root_cluster      = {sc_02F,sc_02E,sc_02D,sc_02C};
    end else begin   // Unknown FileSystem
        filesystem_parsed = UNKNOWN;
    end
end



//----------------------------------------------------------------------------------------------------------------------
// main FSM
//----------------------------------------------------------------------------------------------------------------------
always @ (posedge clk or negedge rstn)
    if(~rstn) begin
        read_start <= 1'b0;
        read_sector_no <= 0;
        use_cluster_addr <= 1'b0;
        filesystem_state <= RESET;
        filesystem <= UNASSIGNED;
        search_fat <= 1'b0;
        cluster_size = 8'h0;
        first_fat_sector_no   = 0;
        first_data_sector_no  = 0;
        curr_cluster          = 0;
        cluster_sector_offset = 8'h0;
        rootdir_sector        = 0;
        rootdir_sectorcount   = 16'h0;
        rootdir_cluster <= 0;
        req_len  <= 0;
        file_done <= 1'b0;
    end else begin
        read_start <= 1'b0;
        file_done  <= 1'b0;
        if(read_done) begin
            case(filesystem_state)
            SEARCH_MBR :    if(is_boot_sector) begin
                                filesystem_state <= SEARCH_DBR;
                                if(~is_dbr) read_sector_no <= dbr_sector_no; use_cluster_addr <= 1'b0;
                            end else begin
                                read_sector_no <= read_sector_no + 1; use_cluster_addr <= 1'b0;
                            end
            SEARCH_DBR :    if(is_boot_sector && is_dbr ) begin
                                if(bytes_per_sector!=16'd512) begin
                                    filesystem_state <= DONE;
                                end else begin
                                    filesystem <= filesystem_parsed;
                                    if(filesystem_parsed==FAT16) begin
                                        cluster_size        = sector_per_cluster;
                                        cluster_shift       <= log2_8(sector_per_cluster);
                                        first_fat_sector_no = read_sector_no + resv_sectors;
                                        
                                        rootdir_sectorcount = rootdir_itemcount / (16'd512/16'd32);
                                        rootdir_sector      = first_fat_sector_no + (number_of_fat==8'd1 ? sectors_per_fat : sectors_per_fat<<1);
                                        first_data_sector_no= rootdir_sector + rootdir_sectorcount - cluster_size*2;
                                        
                                        filesystem_state <= DONE;   // mounted
                                    end else if(filesystem_parsed==FAT32) begin
                                        cluster_size        = sector_per_cluster;
                                        cluster_shift       <= log2_8(sector_per_cluster);
                                        first_fat_sector_no = read_sector_no + resv_sectors;
                                        
                                        first_data_sector_no= first_fat_sector_no + (number_of_fat==8'd1 ? sectors_per_fat : sectors_per_fat<<1) - cluster_size * 2;
                                        
                                        rootdir_cluster    <= root_cluster;
                                        filesystem_state   <= DONE;   // mounted
                                    end else begin
                                        filesystem_state <= DONE;
                                    end
                                end
                            end
            LS_ROOT_FAT16 :     if(file_found && file_size==0) begin
                                    filesystem_state <= DONE;   // empty file
                                    file_done <= 1'b1;
                                end else if(file_found) begin
                                    curr_cluster = file_cluster;
                                    cluster_sector_offset = 8'h0;
                                    use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                    filesystem_state <= READ_A_FILE;
                                end else if(cluster_sector_offset<rootdir_sectorcount) begin
                                    cluster_sector_offset = cluster_sector_offset + 8'd1;
                                    read_sector_no <= rootdir_sector + cluster_sector_offset; use_cluster_addr <= 1'b0;
                                end else begin
                                    filesystem_state <= DONE;   // cant find target file
                                    file_done <= 1'b1;
                                end
            LS_ROOT_FAT32 : if(~search_fat) begin
                                if(file_found && file_size==0) begin
                                    filesystem_state <= DONE;   // empty file
                                    file_done <= 1'b1;
                                end else if(file_found) begin
                                    curr_cluster = file_cluster;
                                    cluster_sector_offset = 8'h0;
                                    use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                    filesystem_state <= READ_A_FILE;
                                end else if(cluster_sector_offset<(cluster_size-1)) begin
                                    cluster_sector_offset = cluster_sector_offset + 8'd1;
                                    use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                end else begin   // read FAT to get next cluster
                                    search_fat <= 1'b1;
                                    cluster_sector_offset = 8'h0;
                                    read_sector_no <= first_fat_sector_no + curr_cluster_fat_no; use_cluster_addr <= 1'b0;
                                end
                            end else begin
                                search_fat <= 1'b0;
                                cluster_sector_offset = 8'h0;
                                if(target_cluster=='h0FFF_FFFF || target_cluster=='h0FFF_FFF8 || target_cluster=='hFFFF_FFFF || target_cluster<2) begin
                                    filesystem_state <= DONE;   // cant find target file
                                    file_done <= 1'b1;
                                end else begin
                                    curr_cluster = target_cluster;
                                    use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                end
                            end
            READ_A_FILE  :  if(~search_fat) begin
                                if(fptr>=file_size) begin
                                    filesystem_state <= DONE;   // whole file delivered
                                    file_done <= 1'b1;
                                end else if(cluster_sector_offset<(cluster_size-1)) begin
                                    cluster_sector_offset = cluster_sector_offset + 8'd1;
                                    use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                end else begin   // read FAT to get next cluster
                                    search_fat <= 1'b1;
                                    cluster_sector_offset = 8'h0;
                                    read_sector_no <= first_fat_sector_no + (filesystem==FAT16 ? curr_cluster_fat_no_fat16 : curr_cluster_fat_no); use_cluster_addr <= 1'b0;
                                end
                            end else begin
                                search_fat <= 1'b0;
                                cluster_sector_offset = 8'h0;
                                if(filesystem==FAT16) begin
                                    if(target_cluster_fat16>=16'hFFF0 || target_cluster_fat16<16'h2) begin
                                        filesystem_state <= DONE;   // cluster chain ended
                                        file_done <= 1'b1;
                                    end else begin
                                        curr_cluster = {16'h0,target_cluster_fat16};
                                        use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                    end
                                end else begin
                                    if(target_cluster=='h0FFF_FFFF || target_cluster=='h0FFF_FFF8 || target_cluster=='hFFFF_FFFF || target_cluster<2) begin
                                        filesystem_state <= DONE;   // cluster chain ended
                                        file_done <= 1'b1;
                                    end else begin
                                        curr_cluster = target_cluster;
                                        use_cluster_addr <= 1'b1;   // address = cluster_lba (shared, computed below)
                                    end
                                end
                            end
            endcase
        end else begin
            case(filesystem_state)
                RESET         : filesystem_state  <= SEARCH_MBR;
                SEARCH_MBR    : read_start <= 1'b1;
                SEARCH_DBR    : read_start <= 1'b1;
                LS_ROOT_FAT16 : read_start <= 1'b1;
                LS_ROOT_FAT32 : read_start <= 1'b1;
                READ_A_FILE   : read_start <= 1'b1;
                DONE          : if(accept) begin
                    // req_name is loaded and aligned by the small block near the top
                    req_len  <= file_name_len;
                    search_fat <= 1'b0;
                    cluster_sector_offset = 8'h0;
                    if(filesystem==FAT16) begin
                        read_sector_no   <= rootdir_sector; use_cluster_addr <= 1'b0;
                        filesystem_state <= LS_ROOT_FAT16;
                    end else begin
                        curr_cluster      = rootdir_cluster;
                        use_cluster_addr <= 1'b1;
                        filesystem_state <= LS_ROOT_FAT32;
                    end
                end
            endcase
        end
    end



//----------------------------------------------------------------------------------------------------------------------
// capture data in FAT table
//----------------------------------------------------------------------------------------------------------------------
always @ (posedge clk or negedge rstn) begin
    if(~rstn) begin
        target_cluster <= 0;
        target_cluster_fat16 <= 16'h0;
    end else begin
        if(search_fat && rvalid) begin
            if(filesystem==FAT16) begin
                if(raddr[8:1]==curr_cluster_fat_offset_fat16)
                    target_cluster_fat16[8*raddr[  0] +: 8] <= rdata;
            end else if(filesystem==FAT32) begin
                if(raddr[8:2]==curr_cluster_fat_offset)
                    target_cluster[8*raddr[1:0] +: 8] <= rdata;
            end
        end
    end
end



sd_spi_sector_reader #(
    .SPI_CLK_DIV ( SPI_CLK_DIV    )
) u_sd_spi_sector_reader (
    .rstn        ( rstn           ),
    .clk         ( clk            ),
    .spi_ssn     ( spi_ssn        ),
    .spi_sck     ( spi_sck        ),
    .spi_mosi    ( spi_mosi       ),
    .spi_miso    ( spi_miso       ),
    .card_type   ( card_type      ),
    .card_stat   ( card_stat      ),
    .start       ( read_start     ),
    .sector_no   ( sector_to_read ),
    .done        ( read_done      ),
    .rvalid      ( rvalid         ),
    .raddr       ( raddr          ),
    .rdata       ( rdata          )
);



//----------------------------------------------------------------------------------------------------------------------
// parse root dir
//----------------------------------------------------------------------------------------------------------------------
reg         fready = 1'b0;            // a file is find when fready = 1
reg  [ 7:0] fnamelen = 0;
reg  [15:0] fcluster = 0;
reg  [31:0] fsize = 0;
reg  [ 7:0] fname     [0:MAX_NAME_LEN-1];   // was 52 chars; names longer than MAX_NAME_LEN can never match anyway
reg  [ 7:0] file_name [0:MAX_NAME_LEN-1];
reg         isshort=1'b0, islongok=1'b0, islong=1'b0, longvalid=1'b0;
reg  [ 5:0] longno = 6'h0;
reg  [ 7:0] lastchar = 8'h0;
reg  [ 7:0] fdtnamelen = 8'h0;
reg  [ 7:0] sdtnamelen = 8'h0;
reg  [ 7:0] file_namelen = 8'h0;
reg  [ 7:0] lfn_idx = 8'h0;
reg  [15:0] file_1st_cluster = 16'h0;
reg  [31:0] file_1st_size = 0;

initial for(i=0;i<MAX_NAME_LEN;i=i+1) begin file_name[i]=8'h0; fname[i]=8'h0; end

always @ (posedge clk or negedge rstn) begin
    if(~rstn) begin
        fready<=1'b0;  fnamelen<=8'h0; file_namelen<=8'h0;
        fcluster<=16'h0;  fsize<=0;
        for(i=0;i<MAX_NAME_LEN;i=i+1) begin file_name[i]<=8'h0; fname[i]<=8'h0; end
        
        {isshort, islongok, islong, longvalid} = 4'b0000;
        longno     = 6'h0;
        lastchar  <= 8'h0;
        fdtnamelen = 8'h0;  sdtnamelen=8'h0;
        file_1st_cluster=16'h0; file_1st_size=0;
    end else if(accept) begin
        fready<=1'b0;  fnamelen<=8'h0;  file_namelen<=8'h0;
        {isshort, islongok, islong, longvalid} = 4'b0000;
        longno     = 6'h0;
        fdtnamelen = 8'h0;  sdtnamelen=8'h0;
    end else begin
        fready<=1'b0;  fnamelen<=8'h0;
        for(i=0;i<MAX_NAME_LEN;i=i+1) fname[i]<=8'h0;
        fcluster<=16'h0;  fsize<=0;
        
        if( rvalid && (filesystem_state==LS_ROOT_FAT16||filesystem_state==LS_ROOT_FAT32) && ~search_fat ) begin
            case(raddr[4:0])
            5'h1A : file_1st_cluster[ 0+:8] = rdata;
            5'h1B : file_1st_cluster[ 8+:8] = rdata;
            5'h1C :    file_1st_size[ 0+:8] = rdata;
            5'h1D :    file_1st_size[ 8+:8] = rdata;
            5'h1E :    file_1st_size[16+:8] = rdata;
            5'h1F :    file_1st_size[24+:8] = rdata;
            endcase
            
            if(raddr[4:0]==5'h0) begin
                {islongok, isshort} = 2'b00;
                fdtnamelen = 8'h0;  sdtnamelen=8'h0;
                
                if(rdata!=8'hE5 && rdata!=8'h2E && rdata!=8'h00) begin
                    if(islong && longno==6'h1)
                        islongok = 1'b1;
                    else
                        isshort = 1'b1;
                end
                
                if(rdata[7]==1'b0 && ~islongok) begin
                    if(rdata[6]) begin
                        {islong,longvalid} = 2'b11;
                        longno = rdata[5:0];
                    end else if(islong) begin
                        if(longno>6'h1 && (rdata[5:0]+6'h1==longno) ) begin
                            islong = 1'b1;
                            longno = rdata[5:0];
                        end else begin
                            islong = 1'b0;
                        end
                    end else
                        islong = 1'b0;
                end else
                    islong = 1'b0;
            end else if(raddr[4:0]==5'hB) begin
                if(rdata!=8'h0F)
                    islong = 1'b0;
                if(rdata!=8'h20)
                    {isshort, islongok} = 2'b00;
            end else if(raddr[4:0]==5'h1F) begin
                if(islongok && longvalid || isshort) begin
                    fready <= 1'b1;
                    fnamelen <= file_namelen;
                    for(i=0;i<MAX_NAME_LEN;i=i+1) fname[i] <= (i<file_namelen) ? file_name[i] : 8'h0;
                    fcluster <= file_1st_cluster;
                    fsize <= file_1st_size;
                end
            end
            
            if(islong) begin
                if(raddr[4:0]>5'h0&&raddr[4:0]<5'hB || raddr[4:0]>=5'hE&&raddr[4:0]<5'h1A || raddr[4:0]>=5'h1C)begin
                    if(raddr[4:0]<5'hB ? raddr[0] : ~raddr[0]) begin
                        lastchar <= rdata;
                        fdtnamelen = fdtnamelen + 8'd1;
                    end else begin
                        lfn_idx = fdtnamelen - 8'd1 + ({2'b00,longno} - 8'd1)*8'd13;   // computed once (was 3 copies)
                        if({rdata,lastchar} == 16'h0000) begin
                            file_namelen <= lfn_idx;
                        end else if({rdata,lastchar} != 16'hFFFF) begin
                            if(rdata == 8'h0) begin
                                if(lfn_idx < MAX_NAME_LEN)
                                    file_name[lfn_idx] <= (lastchar>=8'h61 && lastchar<=8'h7A) ? lastchar&8'b11011111 : lastchar;
                            end else begin
                                longvalid = 1'b0;
                            end
                        end
                    end
                end
            end 
            
            if(isshort) begin
                if(raddr[4:0]<5'h8) begin
                    if(rdata!=8'h20) begin
                        if(sdtnamelen < MAX_NAME_LEN) file_name[sdtnamelen] <= rdata;
                        sdtnamelen = sdtnamelen + 8'd1;
                    end
                end else if(raddr[4:0]<5'hB) begin
                    if(raddr[4:0]==5'h8) begin
                        if(sdtnamelen < MAX_NAME_LEN) file_name[sdtnamelen] <= 8'h2E;
                        sdtnamelen = sdtnamelen + 8'd1;
                    end
                    if(rdata!=8'h20) begin
                        if(sdtnamelen < MAX_NAME_LEN) file_name[sdtnamelen] <= rdata;
                        sdtnamelen = sdtnamelen + 8'd1;
                    end
                end else if(raddr[4:0]==5'hB) begin
                    file_namelen <= sdtnamelen;
                end
            end
            
        end
    end
end



//----------------------------------------------------------------------------------------------------------------------
// compare Target filename with Parsed filename
//----------------------------------------------------------------------------------------------------------------------
wire [8*MAX_NAME_LEN-1:0] found_name;   // parsed name, first character in the top byte
generate
    for (k=0; k<MAX_NAME_LEN; k=k+1) begin : pack_found_name
        assign found_name[(MAX_NAME_LEN-1-k)*8 +: 8] = fname[k];
    end
endgenerate

always @ (posedge clk or negedge rstn)
    if(~rstn) begin
        file_found <= 1'b0;
        file_cluster <= 0;
        file_size <= 0;
    end else if(accept) begin
        file_found <= 1'b0;
        file_cluster <= 0;
        file_size <= 0;
    end else begin
        // only the first match counts; later entries must not clear it
        if(fready && ~file_found && fnamelen==req_len && found_name==req_name) begin
            file_found <= 1'b1;
            file_cluster <= fcluster;
            file_size <= fsize;
        end
    end



//----------------------------------------------------------------------------------------------------------------------
// output file content
//----------------------------------------------------------------------------------------------------------------------
always @ (posedge clk or negedge rstn)
    if(~rstn) begin
        fptr <= 0;
        {outen,outbyte} <= 0;
    end else if(accept) begin
        fptr <= 0;
        {outen,outbyte} <= 0;
    end else begin
        if(rvalid && filesystem_state==READ_A_FILE && ~search_fat && fptr<file_size) begin
            fptr <= fptr + 1;
            {outen,outbyte} <= {1'b1,rdata};
        end else
            {outen,outbyte} <= 0;
    end


endmodule
