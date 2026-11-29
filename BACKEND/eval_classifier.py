import random  
from collections import defaultdict  
from ml_classifier import HybridComplaintClassifier  
corpus = HybridComplaintClassifier.gather_training_corpus()  
by = defaultdict(list)  
for t, l in corpus: by[l].append(t)  
tr = []  
te = []  
random.seed(42) 
for label, texts in by.items():  
    random.shuffle(texts)  
    cut = int(0.8 * len(texts))  
    for t in texts[:cut]: tr.append((t, label))  
    for t in texts[cut:]: te.append((t, label))  
clf = HybridComplaintClassifier(training_corpus=tr)  
cor = sum(1 for t, l in te if clf.classify(t)['category'] == l)  
print('Held-out accuracy: {:.2f}% ({}/{})'.format(100.0 * cor / len(te), cor, len(te))) 
