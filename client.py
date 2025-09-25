#!/usr/bin/env python3
"""
PC Client - Connect to the message server and send/receive messages
"""

import asyncio
import websockets
import json
import sys
import aioconsole
from datetime import datetime

class PCClient:
    def __init__(self):
        self.websocket = None
        self.running = False
        self.client_name = "PC Client"
        
    async def connect_to_server(self, server_url: str):
        """Connect to the WebSocket server"""
        try:
            print(f"Connecting to {server_url}...")
            self.websocket = await websockets.connect(server_url)
            self.running = True
            
            # Register with the server
            await self.register()
            
            print(f"✓ Connected to server at {server_url}")
            print("Type your messages and press Enter to send them to iOS devices")
            print("Type 'quit' or 'exit' to disconnect")
            print("-" * 50)
            
            # Start both input and message listening tasks
            await asyncio.gather(
                self.listen_for_messages(),
                self.handle_input(),
                return_exceptions=True
            )
            
        except websockets.exceptions.InvalidURI:
            print("Error: Invalid server URL")
        except ConnectionRefusedError:
            print("Error: Could not connect to server. Make sure the server is running.")
        except Exception as e:
            print(f"Connection error: {e}")
    
    async def register(self):
        """Register this client with the server"""
        registration_message = {
            'type': 'register',
            'client_type': 'pc',
            'client_name': self.client_name
        }
        await self.websocket.send(json.dumps(registration_message))
    
    async def listen_for_messages(self):
        """Listen for incoming messages from the server"""
        try:
            async for raw_message in self.websocket:
                message = json.loads(raw_message)
                await self.handle_message(message)
                
        except websockets.exceptions.ConnectionClosed:
            print("\nConnection to server lost")
            self.running = False
        except Exception as e:
            print(f"Error receiving messages: {e}")
            self.running = False
    
    async def handle_message(self, message):
        """Handle incoming messages"""
        message_type = message.get('type')
        
        if message_type == 'registration_confirmed':
            print("✓ Successfully registered with server")
            
        elif message_type == 'chat_message':
            sender = message.get('sender', 'Unknown')
            sender_type = message.get('sender_type', 'unknown')
            msg_content = message.get('message', '')
            timestamp = message.get('timestamp', '')
            
            # Format timestamp for display
            try:
                dt = datetime.fromisoformat(timestamp.replace('Z', '+00:00'))
                time_str = dt.strftime('%H:%M:%S')
            except:
                time_str = timestamp
            
            print(f"\n[{time_str}] {sender} ({sender_type}): {msg_content}")
            print("> ", end="", flush=True)  # Show prompt again
            
        elif message_type == 'client_connected':
            client_name = message.get('client_name', 'Unknown')
            client_type = message.get('client_type', 'unknown')
            print(f"\n✓ {client_name} ({client_type}) connected")
            print("> ", end="", flush=True)
            
        elif message_type == 'client_disconnected':
            client_name = message.get('client_name', 'Unknown')
            client_type = message.get('client_type', 'unknown')
            print(f"\n✗ {client_name} ({client_type}) disconnected")
            print("> ", end="", flush=True)
            
        elif message_type == 'error':
            error_msg = message.get('message', 'Unknown error')
            print(f"\nServer error: {error_msg}")
    
    async def handle_input(self):
        """Handle user input asynchronously"""
        while self.running:
            try:
                # Show prompt
                print("> ", end="", flush=True)
                
                # Get user input asynchronously
                user_input = await aioconsole.ainput()
                
                if user_input.lower() in ['quit', 'exit']:
                    await self.disconnect()
                    break
                elif user_input.strip():
                    await self.send_message(user_input)
                    
            except (EOFError, KeyboardInterrupt):
                await self.disconnect()
                break
            except Exception as e:
                print(f"Input error: {e}")
    
    async def send_message(self, message_content: str):
        """Send a chat message to the server"""
        if not self.websocket or not self.running:
            print("Not connected to server")
            return
        
        message = {
            'type': 'chat_message',
            'message': message_content,
            'timestamp': datetime.now().isoformat()
        }
        
        try:
            await self.websocket.send(json.dumps(message))
            print(f"Sent: {message_content}")
        except Exception as e:
            print(f"Error sending message: {e}")
    
    async def disconnect(self):
        """Disconnect from the server"""
        self.running = False
        if self.websocket:
            await self.websocket.close()
            print("Disconnected from server")

async def main():
    """Main function to start the PC client"""
    print("PC Message Client")
    print("=================")
    
    # Get connection details
    server_host = input("Enter server host (default: localhost): ").strip() or "localhost"
    port_input = input("Enter server port (default: 8765): ").strip()
    server_port = int(port_input) if port_input else 8765
    
    client_name = input("Enter your name (default: PC Client): ").strip() or "PC Client"
    
    server_url = f"ws://{server_host}:{server_port}"
    
    client = PCClient()
    client.client_name = client_name
    
    try:
        await client.connect_to_server(server_url)
    except KeyboardInterrupt:
        print("\nDisconnecting...")
        await client.disconnect()

if __name__ == "__main__":
    try:
        # Install aioconsole if not available
        try:
            import aioconsole
        except ImportError:
            print("Installing required dependency...")
            import subprocess
            subprocess.check_call([sys.executable, "-m", "pip", "install", "aioconsole"])
            import aioconsole
        
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nExiting...")
        sys.exit(0)