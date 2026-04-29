class _Node:
    error_code = 0
    server_status = 'alive'

class _Conn:
    def show_current_node(self):
        return _Node()

class ConnectionPool:
    def __init__(self, *args, **kwargs):
        pass
    def get_conn(self):
        return _Conn()
    def release_conn(self, _c):
        return None
    def destroy(self):
        return None
