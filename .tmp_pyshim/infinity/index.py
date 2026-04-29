class IndexType:
    FullText = 'fulltext'
    Secondary = 'secondary'

class IndexInfo:
    def __init__(self, *args, **kwargs):
        self.args = args
        self.kwargs = kwargs
