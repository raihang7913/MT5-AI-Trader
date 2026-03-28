//+------------------------------------------------------------------+
//|                                                   TestSocket.mq5 |
//|                                     Copyright 2026, Antigravity  |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Antigravity"
#property link      "https://www.mql5.com"
#property version   "1.00"
#property script_show_inputs

//+------------------------------------------------------------------+
//| Script program start function                                    |
//+------------------------------------------------------------------+
void OnStart()
  {
   Print("--- STARTED: TestSocket Script ---");
   
   // 1. Create Socket
   int socket = SocketCreate();
   if(socket == INVALID_HANDLE) {
      Print("❌ SocketCreate failed. Error: ", GetLastError());
      return;
   }
   Print("✅ Socket Created");

   // 2. Connect
   if(!SocketConnect(socket, "127.0.0.1", 7777, 5000)) {
      Print("❌ SocketConnect failed (127.0.0.1:7777). Error: ", GetLastError());
      SocketClose(socket);
      return;
   }
   Print("✅ Connected to Server");

   // 3. Send Request
   string req = "GET_SIGNAL|XAUUSDm";
   uchar reqBytes[];
   StringToCharArray(req, reqBytes);
   
   // Send without null terminator
   int sent = SocketSend(socket, reqBytes, StringLen(req));
   if(sent < 0) {
      Print("❌ SocketSend failed. Error: ", GetLastError());
      SocketClose(socket);
      return;
   }
   Print("✅ Request Sent: ", req, " (", sent, " bytes)");

   // 4. Wait & Read Reponse
   uchar rspBytes[];
   ArrayResize(rspBytes, 8192); // IMPORTANT: Allocate Buffer!
   
   uint start = GetTickCount();
   bool dataReceived = false;
   
   Print("⏳ Waiting for response...");
   
   while(GetTickCount() - start < 10000) { // 10s timeout
      if(SocketIsReadable(socket)) {
         Print("👀 Socket allows reading...");
         // Read available data
         int read = SocketRead(socket, rspBytes, 8192, 1000);
         if(read > 0) {
            string rsp = CharArrayToString(rspBytes, 0, read);
            Print("✅ Received ", read, " bytes: ", StringSubstr(rsp, 0, 50), "...");
            
            // 5. Send ACK
            string ack = "ACK";
            uchar ackBytes[];
            StringToCharArray(ack, ackBytes);
            SocketSend(socket, ackBytes, StringLen(ack));
            Print("✅ ACK Sent.");
            
            dataReceived = true;
            break;
         } else {
             int err = GetLastError();
             Print("⚠️ SocketRead returned ", read, ". Error: ", err);
             // Don't break immediately on 0 read if standard TCP behavior
             if (read < 0) break; 
         }
      }
      Sleep(100);
   }
   
   if(!dataReceived) Print("❌ Response Timeout.");
   
   SocketClose(socket);
   Print("--- FINISHED ---");
  }
