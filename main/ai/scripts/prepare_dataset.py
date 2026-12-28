#!/usr/bin/env python3
"""prepare_dataset (template)."""
import argparse
def main():
    p = argparse.ArgumentParser(); p.add_argument("--src", required=True); p.add_argument("--out", required=True); p.parse_args()
    print("[prepare_dataset] TODO: implement transform src->out")
if __name__ == "__main__": main()
