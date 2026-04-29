class InfinityException(Exception):
    pass

class SortType:
    Asc = 'asc'
    Desc = 'desc'

class ConflictType:
    Ignore = 'ignore'

class NetworkAddress:
    def __init__(self, host, port):
        self.host = host
        self.port = port
