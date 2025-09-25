#!/usr/bin/env python3
"""
Message Server - Handles communication between PC client and iOS app
Run this on your PC to act as the central message hub
"""

import asyncio
import websockets
import json
import logging
from datetime import datetime
from typing import Set, Dict, Any

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

class MessageServer:
    def __init__(self):
        self.clients: Set = set()
        self.client_info: Dict = {}
        
    async def register_client(self, websocket, client_type: str, client_name: str):
        """Register a new client connection"""
        self.clients.add(websocket)
        self.client_info[websocket] = {
            'type': client_type,
            'name': client_name,
            'connected_at': datetime.now().isoformat()
        }
        logger.info(f"Client registered: {client_name} ({client_type})")
        
        # Notify all clients about the new connection
        await self.broadcast_message({
            'type': 'client_connected',
            'client_name': client_name,
            'client_type': client_type,
            'timestamp': datetime.now().isoformat()
        }, exclude=websocket)
    
    async def unregister_client(self, websocket):
        """Unregister a client connection"""
        if websocket in self.clients:
            client_info = self.client_info.get(websocket, {})
            self.clients.remove(websocket)
            del self.client_info[websocket]
            
            logger.info(f"Client disconnected: {client_info.get('name', 'Unknown')}")
            
            # Notify remaining clients about the disconnection
            await self.broadcast_message({
                'type': 'client_disconnected',
                'client_name': client_info.get('name', 'Unknown'),
                'client_type': client_info.get('type', 'Unknown'),
                'timestamp': datetime.now().isoformat()
            })
    
    async def broadcast_message(self, message: Dict[str, Any], exclude=None):
        """Broadcast message to all connected clients"""
        if not self.clients:
            return
            
        message['server_timestamp'] = datetime.now().isoformat()
        message_json = json.dumps(message)
        
        # Create list of clients to send to (excluding sender if specified)
        target_clients = [client for client in self.clients if client != exclude]
        
        if target_clients:
            await asyncio.gather(
                *[self.send_safe(client, message_json) for client in target_clients],
                return_exceptions=True
            )
    
    async def send_safe(self, websocket, message: str):
        """Safely send message to a client"""
        try:
            await websocket.send(message)
        except websockets.exceptions.ConnectionClosed:
            # Client disconnected, will be handled by the connection handler
            pass
        except Exception as e:
            logger.error(f"Error sending message: {e}")
    
    async def handle_client(self, websocket, path=None):
        """Handle individual client connections"""
        client_registered = False
        
        try:
            async for raw_message in websocket:
                try:
                    message = json.loads(raw_message)
                    message_type = message.get('type')
                    
                    if message_type == 'register':
                        client_type = message.get('client_type', 'unknown')
                        client_name = message.get('client_name', 'Unknown Client')
                        await self.register_client(websocket, client_type, client_name)
                        client_registered = True
                        
                        # Send registration confirmation
                        await websocket.send(json.dumps({
                            'type': 'registration_confirmed',
                            'message': 'Successfully connected to server'
                        }))
                        
                    elif message_type == 'chat_message':
                        if client_registered:
                            sender_info = self.client_info.get(websocket, {})
                            await self.broadcast_message({
                                'type': 'chat_message',
                                'sender': sender_info.get('name', 'Unknown'),
                                'sender_type': sender_info.get('type', 'unknown'),
                                'message': message.get('message', ''),
                                'timestamp': datetime.now().isoformat()
                            }, exclude=websocket)
                        else:
                            await websocket.send(json.dumps({
                                'type': 'error',
                                'message': 'Please register first'
                            }))
                    
                    elif message_type == 'ping':
                        await websocket.send(json.dumps({
                            'type': 'pong',
                            'timestamp': datetime.now().isoformat()
                        }))
                        
                except json.JSONDecodeError:
                    await websocket.send(json.dumps({
                        'type': 'error',
                        'message': 'Invalid JSON format'
                    }))
                except Exception as e:
                    logger.error(f"Error handling message: {e}")
                    
        except websockets.exceptions.ConnectionClosed:
            logger.info("Client connection closed")
        except Exception as e:
            logger.error(f"Error in client handler: {e}")
        finally:
            if client_registered:
                await self.unregister_client(websocket)

async def main():
    """Start the WebSocket server"""
    server_instance = MessageServer()
    
    # Get server configuration
    host = input("Enter server host (default: localhost): ").strip() or "localhost"
    port_input = input("Enter server port (default: 8765): ").strip()
    port = int(port_input) if port_input else 8765
    
    print(f"\nStarting message server on {host}:{port}")
    print("Waiting for connections...")
    print("Press Ctrl+C to stop the server")
    
    try:
        # Updated server creation for newer websockets versions
        async with websockets.serve(
            lambda websocket: server_instance.handle_client(websocket, None),
            host, 
            port
        ):
            logger.info(f"Server started on ws://{host}:{port}")
            await asyncio.Future()  # Run forever
    except KeyboardInterrupt:
        print("\nShutting down server...")
        logger.info("Server stopped")

if __name__ == "__main__":
    asyncio.run(main())