import csv
import matplotlib.pyplot as plt

runs = []
times = []

with open("results.csv", newline="") as f:
    reader = csv.DictReader(f)

    for row in reader:
        runs.append(int(row["run"]))
        times.append(float(row["time_ms"]))

plt.plot(runs, times, marker="o")

plt.xlabel("Run")
plt.ylabel("Execution time (ms)")
plt.title("Execution time per run")
plt.grid(True)

plt.show()