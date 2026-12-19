#!/bin/sh

case "$1" in
    start)
        # start riserbot frontend & backend
        /etc/init.d/S95riserbotd start
        /etc/init.d/S96riserbot-frontend start
        ;;
    stop)
        # stop riserbot frontend & backend
        /etc/init.d/S96riserbot-frontend stop
        /etc/init.d/S95riserbotd stop
        ;;
    restart)
        # restart riserbot frontend & backend
        "$0" stop
        sleep 1
        "$0" start
        ;;
    *)
    echo "$0 {start|stop|restart}"
    exit 1
    ;;
esac