from __future__ import annotations


class KMeans:
    def __init__(self, n_clusters=2, random_state=None, n_init="auto"):
        self.n_clusters = n_clusters
        self.random_state = random_state
        self.n_init = n_init
        self.labels_ = []

    def fit(self, x):
        self.labels_ = [0 for _ in range(len(x))]
        return self

    def fit_predict(self, x):
        self.fit(x)
        return self.labels_
