for i in $(seq 1 10000)
do
  curl a94c29af557ba480d809223c83bef0eb-150284561.eu-central-1.elb.amazonaws.com > test.txt
done
