import socket
import sys

HOST = '127.0.0.1'
PORT = 7777

def test_connection():
    print(f"--- Testing Connection to {HOST}:{PORT} ---")
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            s.settimeout(10)
            print("1. Connecting...")
            s.connect((HOST, PORT))
            print("   Connected!")

            # Prepare Request
            # Note: MQL5 sends null-terminated string or bytes. Python sends bytes.
            request = "GET_SIGNAL|XAUUSDm"
            print(f"2. Sending: {request}")
            s.sendall(request.encode('utf-8'))

            print("3. Waiting for Response...")
            data = b""
            while True:
                chunk = s.recv(4096)
                if not chunk:
                    break
                data += chunk
                # If we get a newline, we assume end of message (as per server logic)
                if b"\n" in chunk: 
                    break
            
            response = data.decode('utf-8').strip()
            print(f"   Received: {response}")

            # Send ACK
            print("4. Sending ACK...")
            s.sendall(b"ACK")
            print("   ACK Sent.")
            
            print("5. Closing...")
    except ConnectionRefusedError:
        print("❌ Connection Refused. Is the server running?")
    except Exception as e:
        print(f"❌ Error: {e}")

if __name__ == "__main__":
    test_connection()
