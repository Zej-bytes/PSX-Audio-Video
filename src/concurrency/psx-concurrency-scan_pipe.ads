with PSX.IO.Index_File;

package PSX.Concurrency.Scan_Pipe is

   --  Double-buffered asynchronous read-ahead disc scanner.
   --  A dedicated Prefetch Reader task reads 256-sector contiguous chunks into
   --  a protected ring buffer while the Scanner task concurrently parses
   --  ISO-9660 structures and runs the SPARK PSX.Index claim pipeline.
   procedure Scan_Disc_Concurrent
     (Disc_Path : String;
      Catalog   : out PSX.IO.Index_File.Disc_Catalog;
      Cancel    : Cancel_Token_Access := null;
      Progress  : Progress_Monitor_Access := null;
      Status    : out Status_Code);

end PSX.Concurrency.Scan_Pipe;
